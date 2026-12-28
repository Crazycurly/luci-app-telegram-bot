'use strict';

const fs = require('fs');
const ubus = require('ubus');
const loop = require('uloop');
const db = require('telegram.storage');
const devices = require('telegram.devices');
const engine = require('telegram.engine');
const messages = require('telegram.messages');
const transport = require('telegram.transport');
const deliver = require('telegram.deliver');
const sys = require('luci.core');

db.init();
const cfg = db.settings();
if (cfg.enabled != '1') exit(0);
const field = db.validate(cfg, map(db.languages(), entry=>entry.code), db.validToken(db.token()));
if (field && field != 'notification_locale') {
	db.logEvent('service','failure','settings');
	exit(1);
}
if (field) {
	cfg.notification_locale = 'en';
	db.logEvent('service','failure','locale');
}

loop.init();
const bus = ubus.connect();
if (!bus) exit(1);

const bootId = trim(fs.readfile('/proc/sys/kernel/random/boot_id') || '');
const startup = sys.sysinfo().uptime;
const persistent = db.root+'/known.json';
const known = db.read(persistent, { hosts:{} });
const state = db.read(db.run+'/state', { ips:{}, current:{}, hosts:{}, groups:{} });
const work = {};
const ipValid = {};
let leaseEvents = {};
let initialBoot = ARGV[0]=='boot' && cfg.boot=='1' && state.boot != bootId;
let nextScan = 0, nextIP = 0, nextExternal = 0, nextLog = 0, nextPulse = 0;
let dirty = false, lastMinute = '', logCursor = null;
let sendCount = 0, probes = 0;
const pending = {};

// The child is short lived and does no work on the parent's ubus connection.
function asyncJob(key, job, done) {
	if (work[key]) return;
	work[key] = loop.task(function(pipe) {
		let result;
		try { result = job(); }
		catch (e) { result = null; }
		pipe.send({ value:result });
	}, function(packet) {
		if (!packet) return;
		delete work[key];
		done(packet.value);
	});
	if (!work[key]) done(null);
}

function emit(event) {
	if (!event) return;
	let when = time();
	// No outbox. Bound process count even during a login or lease storm.
	if (sendCount >= 4) {
		db.logEvent(event.kind,'failure','busy');
		return;
	}
	sendCount++;
	asyncJob('send.' + (++state.serial), () => deliver(cfg, event, when), outcome => {
		sendCount--;
		if (!outcome) db.logEvent(event.kind,'failure','internal');
	});
}
state.serial = 0;

function changeIP(family, source, value) {
	if (!value && ipValid[family] !== false)
		db.logEvent('ip','failure','ip_source','IPv'+family);
	ipValid[family] = !!value;
	let before = state.ips['v'+family];
	let event = engine.ipChange(state.ips,family,source,value);
	if ((!before && value) || event || (value && source != before?.source)) dirty = true;
	if (cfg.ip=='1') emit(event);
}

function checkExternal(key,mode,family) {
	asyncJob(key, () => transport.external(mode,family), value=>changeIP(family,mode,value));
}

function checkIPs(now) {
	for (let family in [4,6]) {
		let key = 'ipv'+family, mode = cfg[key+'_source'], iface = cfg[key+'_interface'];
		if (mode == 'interface' && now >= nextIP) {
			let data = bus.call('network.interface.'+iface,'status',{});
			let val = data?.up ? engine.addresses(data['ipv'+family+'-address'], family) : null;
			changeIP(family,'interface:'+iface,val);
		}
		else if ((mode=='ipify' || mode=='ifconfig') && now >= nextExternal) {
			checkExternal(key,mode,family);
		}
	}
	if (now >= nextIP) nextIP = now + 30;
	if (now >= nextExternal) nextExternal = now + int(cfg.ip_interval);
}

function checkLogin(now) {
	if (cfg.login!='1' && cfg.failures!='1') return;
	let rows = bus.call('log','read',{ stream:false, lines:128 })?.log;
	if (type(rows) != 'array') {
		if (state.logError !== true) db.logEvent('service','failure','log_source');
		state.logError = true;
		return;
	}
	state.logError = false;
	// Skip history at service start. IDs distinguish identical log lines at the same time.
	let last = length(rows) ? rows[length(rows)-1] : null;
	if (logCursor != null) {
		for (let row in rows) {
			if (row.time < logCursor.time || (row.time == logCursor.time && row.id <= logCursor.id)) continue;
			if (row.source != 1) continue;
			let event = engine.login(row.msg);
			if (!event) continue;
			let alert = engine.authEvent(state.groups, event, int(row.time/1000), cfg);
			dirty = true;
			emit(alert);
		}
	}
	if (last) logCursor = { time:last.time, id:last.id };
	else logCursor = { time:0, id:-1 };
}

function identify(id, host) {
	let prev = state.hosts[id] || known.hosts[id] || {};
	return {
		name:cfg.devices[id]?.alias || host?.name || prev.name || id,
		ip:host?.ip || prev.ip || '', mac:id
	};
}

function remember(seen) {
	let delta = engine.discover(known,seen,cfg.discovery=='1');
	if (delta.changed) db.save(persistent,known);
	for (let event in delta.events) emit(event);
}

function observed(id, host, online, stamp) {
	let data = identify(id,host);
	state.hosts[id] = { ip:data.ip, name:host?.name || known.hosts[id]?.name || '',
		online, checked:stamp };
	dirty = true;
	if (online && !known.hosts[id]) {
		let one = {};
		one[id] = data;
		remember(one);
	}
	if (cfg.tracking=='1' && cfg.devices[id]?.track) {
		emit(engine.observe(state.current,id,online,data));
	} else delete state.current[id];
}

// Use a fresh function scope per probe. Never treat a missing interface as packet loss.
function checkDevice(dev,ip,id,host,stamp) {
	probes++;
	asyncJob('probe.'+id, () => devices.probe(dev,ip,id), online => {
		probes--;
		let ready = bus.call('network.interface.'+cfg.lan,'status',{});
		if (!state.available || !ready?.up || ready.l3_device != dev || !devices.contains(ready,ip))
			online = null;
		if (state.hosts[id]?.checked > stamp) return;
		if (online == null && state.hosts[id]?.online !== null)
			db.logEvent('service','failure','probe',id);
		observed(id,{ ip, name:host.name },online,stamp);
	});
}

function startProbes() {
	for (let id in keys(pending)) {
		if (probes >= 8) break;
		let job = pending[id];
		delete pending[id];
		checkDevice(job.dev,job.ip,id,job.host,time());
	}
}

function scanLAN() {
	let scan = devices.snapshot(bus,cfg.lan,time());
	let stamp = time();
	if (!scan) {
		if (state.available !== false) db.logEvent('service','failure','lan');
		state.available = false;
		for (let id in keys(pending)) delete pending[id];
		dirty = true;
		return;
	}
	state.available = true;
	state.scanned = stamp;
	let seen = {};
	// A lease proves a device was seen, not that it is still online.
	for (let id,ip in scan.leasesByMac) seen[id] = {ip,name:scan.names[id] || ''};
	for (let id,host in scan.hosts) seen[id] = host;
	for (let id,ip in leaseEvents) {
		if (devices.contains(scan.iface,ip)) seen[id] = {ip,name:scan.names[id] || ''};
	}
	leaseEvents = {};
	remember(seen);
	let ids = {};
	for (let set in [seen,cfg.devices,state.hosts]) for (let id in keys(set)) ids[id] = true;
	for (let id in keys(ids)) {
		let host = seen[id] || {};
		if (scan.hosts[id] && (scan.wifi[id] || !cfg.devices[id]?.track || cfg.tracking!='1')) {
			delete pending[id];
			observed(id,host,true,stamp);
			continue;
		}
		let ip = scan.candidates[id] || state.hosts[id]?.ip || known.hosts[id]?.ip;
		if (cfg.tracking=='1' && cfg.devices[id]?.track && ip &&
		    engine.address(ip,4) && devices.contains(scan.iface,ip)) {
			if (!work['probe.'+id]) pending[id] = { dev:scan.dev, ip, host };
		} else observed(id,host,scan.hosts[id] ? true : null,stamp);
	}
	startProbes();
	dirty = true;
}

function summary() {
	let uptime = sys.sysinfo().uptime, d = { days:int(uptime/86400), hours:int(uptime/3600)%24,
		minutes:int(uptime/60)%60, visible:0, total:0, up:0, down:0, unknown:0, ips:[] };
	for (let id,host in state.hosts) if (host.online === true) d.visible++;
	if (!state.available) d.visible = null;
	for (let id,device in cfg.devices) {
		if (!device.track) continue;
		d.total++;
		let found = state.available ? state.hosts[id]?.online : null;
		if (found === true) d.up++;
		else if (found === false) d.down++;
		else d.unknown++;
	}
	for (let family in [4,6]) {
		let source = cfg['ipv'+family+'_source'];
		if (source!='off') push(d.ips,{ family, source, value:ipValid[family] ? state.ips['v'+family]?.value : null });
	}
	return { kind:'daily',data:d };
}

function boot(now) {
	if (!initialBoot) return;
	let up = sys.sysinfo().uptime;
	let interfaces = bus.call('network.interface','dump',{})?.interface || [];
	let ready = false;
	for (let iface in interfaces) {
		if (!iface.up) continue;
		for (let route in iface.route || [])
			if (route.mask === 0) ready = true;
	}
	ready = ready && now >= 1735689600;
	if (!ready && up-startup < 120) return;
	state.boot = bootId;
	initialBoot = false;
	db.save(db.run+'/state',state);
	if (ready) emit({kind:'boot'});
	else db.logEvent('boot','failure','network');
}

function tick() {
	let now = time(), up = sys.sysinfo().uptime;
	checkIPs(up);
	if (up>=nextScan) {
		scanLAN();
		nextScan = up+int(cfg.check_interval);
	}
	else if (length(keys(pending))) startProbes();
	if (up>=nextLog) {
		checkLogin(now);
		nextLog = up+2;
	}
	if (up>=nextPulse) {
		boot(now);
		db.save(db.run+'/heartbeat',{when:now,uptime:up});
		nextPulse = up+10;
	}
	let stamp = messages.timestamp(now), today = substr(stamp,0,10), hm = substr(stamp,11,5);
	if (lastMinute != hm) {
		lastMinute = hm;
		if (engine.dailyDue(db.read(db.root+'/last-day',''),today,hm,cfg)) {
			db.save(db.root+'/last-day',today);
			emit(summary());
		}
	}
	if (dirty) {
		db.save(db.run+'/state',state);
		dirty = false;
	}
}

const leaseListener = bus.listener('telegram_bot.lease', function(name,data) {
	let id = engine.mac(data.mac), ip = engine.address(data.ip,4);
	if (id && ip) {
		leaseEvents[id] = ip;
		nextScan = 0;
	}
});
const interfaceListener = bus.listener('network.interface', function() { nextIP = 0; });
let timer;
timer = loop.timer(1,function() {
	try { tick(); }
	catch (err) {
		warn('Telegram monitor failed at ', err.stacktrace?.[0]?.line || 0, '\n');
		exit(1);
	}
	timer.set(1000);
});
loop.run();

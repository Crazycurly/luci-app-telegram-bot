'use strict';

const sys = require('luci.core');
const db = require('telegram.storage');
const devices = require('telegram.devices');
const engine = require('telegram.engine');
const transport = require('telegram.transport');

// Both scheduled and on-demand reports count the same device observations.
function summary(cfg, state, addresses, known) {
	let uptime = sys.sysinfo().uptime, d = { days:int(uptime/86400), hours:int(uptime/3600)%24,
		minutes:int(uptime/60)%60, visible:0, total:0, up:0, down:0, unknown:0, ips:[] };
	d.devices = devices.inventory(known,state.hosts,cfg.devices,state.available);
	for (let row in d.devices) {
		if (row.status=='online') d.visible++;
		if (!row.track) continue;
		d.total++;
		if (row.status=='online') d.up++;
		else if (row.status=='offline') d.down++;
		else d.unknown++;
	}
	if (!state.available) d.visible = null;
	for (let family in [4,6]) {
		let source = cfg['ipv'+family+'_source'];
		if (source!='off') push(d.ips,{ family, source, value:addresses[family] ?? null });
	}
	return { kind:'daily', data:d };
}

function interfaceAddress(bus, iface, family) {
	let data = bus?.call('network.interface.'+iface,'status',{});
	return data?.up ? engine.addresses(data['ipv'+family+'-address'], family) : null;
}

function current(cfg) {
	let bus = require('ubus').connect(), addresses = {};
	for (let family in [4,6]) {
		let key = 'ipv'+family, source = cfg[key+'_source'];
		if (source=='interface')
			addresses[family] = interfaceAddress(bus,cfg[key+'_interface'],family);
		else if (source=='ipify' || source=='ifconfig')
			addresses[family] = transport.external(source,family);
	}

	// A running monitor has the results of active probes. If unavailable,
	// read passive LAN evidence without updating inventory or firing alerts.
	let state = db.read(db.run+'/state',{}), beat = db.read(db.run+'/heartbeat',{});
	let age = sys.sysinfo().uptime - (beat.uptime ?? -100), now = time();
	if (cfg.enabled!='1' || age<0 || age>=35 || state.lan!=cfg.lan || !state.available ||
	    !state.scanned || state.scanned>now || now-state.scanned>int(cfg.check_interval)+10) {
		let scan = bus ? devices.snapshot(bus,cfg.lan,now) : null;
		let hosts = {};
		// Keep identities but discard stale presence. A lease alone is not proof of life.
		for (let id,host in state.hosts || {}) hosts[id] = {name:host.name, ip:host.ip};
		for (let id,ip in scan?.leasesByMac || {})
			hosts[id] = {name:scan.names[id] || hosts[id]?.name, ip};
		for (let id,host in scan?.hosts || {})
			hosts[id] = {online:true, name:host.name || hosts[id]?.name, ip:host.ip || hosts[id]?.ip};
		state = { available:!!scan, hosts };
	}
	let known = db.read(db.root+'/known.json',{}).hosts || {};
	let event = summary(cfg,state,addresses,known);
	event.manual = true;
	return event;
}

return { summary, current, interfaceAddress };

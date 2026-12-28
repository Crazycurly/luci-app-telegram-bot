'use strict';

const fs = require('fs');
const engine = require('telegram.engine');

function contains(iface, ip) {
	let a = iptoarr(ip);
	if (length(a) != 4 || !a[0] || a[0] >= 224 || a[0] == 127) return false;
	for (let local in iface['ipv4-address'] || []) {
		let b = iptoarr(local.address);
		if (local.address == ip) return false;
		if (length(b) != 4 || !local.mask) continue;
		let same = true;
		for (let i=0; i<4; i++) {
			let bits = min(8,max(0,int(local.mask)-8*i));
			if ((a[i] >> (8-bits)) != (b[i] >> (8-bits))) same = false;
		}
		if (same) return true;
	}
	return false;
}

function validDevice(dev) {
	return type(dev) == 'string' && length(dev) > 0 && length(dev) <= 32 &&
	       !match(dev,/[[:cntrl:]]|[^a-zA-Z0-9_.-]/) && substr(dev,0,1) != '-';
}

function snapshot(bus, lan, now) {
	let iface = bus.call('network.interface.'+lan,'status',{});
	let dev = iface?.l3_device;
	if (!iface?.up || !validDevice(dev) || !fs.stat('/sys/class/net/'+dev)) return null;
	let arp = fs.readfile('/proc/net/arp');
	if (!arp || !match(arp,/^IP address/)) return null;
	let hosts = {}, names = {}, wifi = {}, candidates = {}, leasesByMac = {};
	let leases = fs.readfile('/tmp/dhcp.leases');
	if (leases == null && fs.stat('/tmp/dhcp.leases')) return null;
	for (let line in split(leases || '','\n')) {
		let parts = split(trim(line), /[ \t]+/);
		let id = engine.mac(parts[1]), ip = engine.address(parts[2],4);
		if (!id || !ip || !contains(iface, ip) || (int(parts[0]) && int(parts[0]) < now)) continue;
		if (parts[3] && parts[3] != '*' && length(parts[3]) <= 100)
			names[id] = replace(parts[3], /[[:cntrl:]]/g, '');
		candidates[id] = leasesByMac[id] = ip;
	}
	for (let line in split(arp,'\n')) {
		let parts = split(trim(line), /[ \t]+/);
		if (parts[5] != dev || !(int(parts[2],16) & 2)) continue;
		let id = engine.mac(parts[3]), ip = engine.address(parts[0],4);
		if (id && ip && contains(iface,ip)) candidates[id] = ip;
	}
	let self = engine.mac(trim(fs.readfile('/sys/class/net/'+dev+'/address') || ''));
	let services = bus.list();
	if (!services) return null;
	for (let service in services) {
		if (!match(service, /^hostapd\.[a-zA-Z0-9_.-]+$/)) continue;
		let radio = substr(service,8);
		if (radio != dev && !fs.stat('/sys/class/net/'+dev+'/brif/'+radio)) continue;
		let response = bus.call(service,'get_clients',{});
		if (type(response?.clients) != 'object') return null;
		for (let k, station in response.clients) {
			let id = engine.mac(k);
			if (id && id != self && station.assoc && station.authorized) {
				wifi[id] = true;
				hosts[id] = { ip:candidates[id] || '', name:names[id] || '' };
			}
		}
	}
	if (self) {
		delete candidates[self];
		delete leasesByMac[self];
	}
	// Do not actively poll every LAN client. A stale neighbor is a hint only.
	let fd = fs.popen('/sbin/ip neigh show dev '+dev+' 2>/dev/null','r');
	if (fd) {
		let rows = fd.read('all');
		if (fd.close() === 0) {
			for (let line in split(rows || '', '\n')) {
				let m = match(line, /^([^ ]+) .*lladdr ([0-9A-Fa-f:]{17}) .*REACHABLE$/);
				let id = m ? engine.mac(m[2]) : null;
				if (!id || id == self) continue;
				let ip = engine.address(m[1]);
				if (ip && (!hosts[id] || engine.address(ip,4)))
					hosts[id] = { ip, name:names[id] || '' };
			}
		}
	}
	return { iface, dev, hosts, names, wifi, candidates, leasesByMac };
}

function interpret(status, output, id) {
	let reply = match(output, /\[([0-9A-Fa-f:]{17})\]/);
	if (status === 0 && reply) return engine.mac(reply[1]) == id;
	// A missing route, permission error or vanished interface is not a timeout.
	if (status === 1 && match(output,/Sent 1 probes? /) && match(output,/Received 0 responses?/))
		return false;
	return null;
}

function probe(dev, ip, id) {
	if (!validDevice(dev) || !engine.address(ip,4) || !engine.mac(id)) return null;
	let fd = fs.popen('LC_ALL=C /usr/bin/arping -f -c 1 -w 1 -I '+dev+' '+ip+' 2>&1','r');
	if (!fd) return null;
	let output = fd.read('all');
	return interpret(fd.close(),output || '',id);
}

// New and previously discovered devices inherit tracking without a UCI write.
// Only a saved per-device opt-out changes that default.
function tracked(configured, id) {
	return configured?.[id]?.track !== false;
}

// LuCI and both report paths share one row per MAC, including devices
// seen only in previous scans and devices configured without a lease.
function inventory(known, hosts, configured, available) {
	let rows = [], ids = {};
	for (let group in [known,hosts,configured])
		for (let id in keys(group || {})) ids[id] = true;
	for (let id in sort(keys(ids))) {
		let host = hosts?.[id], dev = configured?.[id], prior = known?.[id];
		let online = available ? host?.online : null;
		push(rows,{
			mac:id, name:host?.name || prior?.name || '',
			ip:host?.ip || prior?.ip || '', alias:dev?.alias || '',
			track:tracked(configured,id), checked:host?.checked || 0,
			status:online === true ? 'online' : online === false ? 'offline' : 'unknown'
		});
	}
	return rows;
}

return { contains, snapshot, probe, interpret, tracked, inventory };

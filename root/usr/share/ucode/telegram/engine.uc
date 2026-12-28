'use strict';

// State transitions have no I/O. A failed delivery must never undo a transition.
function mac(value) {
	if (type(value) != 'string' || length(value) != 17 || !match(value, /^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$/))
		return null;
	return value == '00:00:00:00:00:00' || (hex(substr(value, 0, 2)) & 1) ? null : uc(value);
}

function address(value, family) {
	if (type(value) != 'string' || !length(value) || match(value, /[[:cntrl:]]|[^0-9A-Fa-f:.]/))
		return null;
	let bytes = iptoarr(value);
	if (!bytes || (family && length(bytes) != (family == 4 ? 4 : 16)))
		return null;
	return arrtoip(bytes);
}

function addresses(rows, family) {
	if (type(rows) != 'array')
		return null;
	let result = [];
	for (let item in rows) {
		let ip = address(item.address, family);
		if (!ip || item.valid === 0 || item.preferred === 0 ||
		    match(ip, /^(::1?$|fe[89ab]|ff|127\.|0\.|169\.254\.)/i))
			continue;
		if (index(result, ip) < 0) push(result, ip);
	}
	return length(result) ? join(', ', sort(result)) : null;
}

function ipChange(state, family, source, value) {
	if (!value) return null;
	let key = 'v' + family;
	let old = state[key];
	state[key] = { source, value };
	if (old && old.source == source && old.value != value)
		return { kind: 'ip', data: { family, source: split(source, ':')[0], old: old.value, value } };
	return null;
}

function login(line) {
	if (type(line) != 'string' || match(line, /[[:cntrl:]]/)) return null;
	let m = match(line, /^(dispatcher\.uc: |uhttpd(\[[0-9]+\])?: )?luci: (accepted|failed) login on [^ ]+ for [^ ]+ from ([^ ]+)$/);
	if (m) {
		let ip = address(m[4]);
		return ip ? { service: 'LuCI', ip, success: m[3] == 'accepted' } : null;
	}
	m = match(line, /^dropbear(\[[0-9]+\])?: (.+)$/);
	if (!m || match(m[2], /extra auth required|partial success/i))
		return null;
	let success = match(m[2], /^(Password|Pubkey|Public key) auth succeeded for /);
	if (!success && !match(m[2], /^(Bad password attempt for |Login attempt for nonexistent user |Bad public key attempt for )/))
		return null;
	// Only use the peer at the end, never text supplied by the login name.
	let peer = match(m[2], / from \[?([0-9a-fA-F:.]+)\]?:[0-9]+$/);
	let ip = peer ? address(peer[1]) : null;
	return ip ? { service: 'SSH', ip, success: !!success } : null;
}

function authEvent(groups, event, now, cfg) {
	let key = event.service + '/' + event.ip;
	let data = { service: event.service, ip: event.ip };
	if (event.success) {
		delete groups[key];
		return cfg.login == '1' ? { kind: 'login', data } : null;
	}
	if (cfg.failures != '1') return null;
	let period = int(cfg.window_seconds), threshold = int(cfg.threshold);
	let group = groups[key];
	if (!group || now - group.last >= period || now < group.last) {
		let names = keys(groups);
		if (length(names) >= 256)
			delete groups[sort(names, (a,b) => groups[a].last - groups[b].last)[0]];
		group = groups[key] = { times: [] };
	}
	group.last = now;
	if (group.sent) return null;
	group.times = filter(group.times, t => now - t < period);
	push(group.times, now);
	if (length(group.times) < threshold) return null;
	group.sent = true;
	group.times = [];
	data.count = threshold;
	data.seconds = period;
	return { kind: 'failures', data };
}

function observe(current, id, online, data) {
	// null denotes unavailable evidence, never a missed probe.
	if (type(online) != 'bool') return null;
	let before = current[id];
	current[id] = online;
	if (type(before) != 'bool' || before === online) return null;
	return { kind: online ? 'online' : 'offline', data };
}

function discover(known, seen, enabled) {
	let events = [], changed = false, first = !known.initialized;
	if (!enabled || seen == null) return { events, changed };
	known.hosts ||= {};
	for (let id, host in seen) {
		if (!mac(id) || known.hosts[id]) continue;
		known.hosts[id] = { name: host.name || '', ip: host.ip || '' };
		changed = true;
		if (!first) push(events, { kind: 'new', data: { mac: id, ip: host.ip || '-', name: host.name || id } });
	}
	if (first) {
		changed = known.initialized = true;
		push(events, { kind: 'initial', data: { count: length(keys(seen)), hosts: seen } });
	}
	return { events, changed };
}

function dailyDue(stamp, date, hm, cfg) {
	return cfg.daily == '1' && hm == cfg.daily_time && stamp != date;
}

return { mac, address, addresses, ipChange, login, authEvent, observe, discover, dailyDue };

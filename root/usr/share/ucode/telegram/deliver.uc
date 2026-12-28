'use strict';

const fs = require('fs');
const db = require('telegram.storage');
const messages = require('telegram.messages');
const transport = require('telegram.transport');

function deliver(cfg, event, stamp) {
	let outcome;
	try {
		let name = cfg.name || trim(fs.readfile('/proc/sys/kernel/hostname') || '') || 'OpenWrt';
		let body = messages.format(messages.catalog(cfg.notification_locale), event, name, stamp);
		outcome = transport.send(cfg, body);
	} catch (err) {
		outcome = { status:'failure', detail:'internal' };
	}
	let info = event.data || {};
	let label = info.mac || info.ip || (info.family ? 'IPv'+info.family : '');
	db.logEvent(event.kind, outcome.status, outcome.detail, label);
	return outcome;
}
return deliver;

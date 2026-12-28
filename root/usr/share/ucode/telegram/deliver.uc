'use strict';

const fs = require('fs');
const db = require('telegram.storage');
const messages = require('telegram.messages');
const transport = require('telegram.transport');

function deliver(cfg, event, stamp, progress) {
	let outcome;
	try {
		let name = cfg.name || trim(fs.readfile('/proc/sys/kernel/hostname') || '') || 'OpenWrt';
		let pages = messages.pages(messages.catalog(cfg.notification_locale), event, name, stamp);
		for (let i,body in pages) {
			// Keep a single report in one worker and pace group messages.
			if (i>0) sleep(substr(cfg.chat_id,0,1)=='-' ? 3100 : 1100);
			outcome = transport.send(cfg, body);
			if (outcome.status!='sent') break;
			if (progress && i+1<length(pages)) progress(i+1,length(pages));
		}
	} catch (err) {
		outcome = { status:'failure', detail:'internal' };
	}
	let info = event.data || {};
	let label = event.manual ? 'manual' : info.mac || info.ip || (info.family ? 'IPv'+info.family : '');
	db.logEvent(event.sample ? 'test' : event.kind, outcome.status, outcome.detail, event.sample || label);
	return outcome;
}
return deliver;

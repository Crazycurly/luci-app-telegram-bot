'use strict';

const fs = require('fs');
const db = require('telegram.storage');
const engine = require('telegram.engine');

// Only fixed endpoints and validated numeric parameters can enter curl's
// config. The request body is a separate file, never part of a command.
function request(url, family, payload) {
	let dir = fs.mkdtemp(db.run+'/http-XXXXXX');
	if (!dir) return { status:'failure', detail:'storage' };
	let result = { status:'failure', detail:'network' };
	try {
		let cmd = '/usr/bin/curl -q -s --proto =https --connect-timeout 4 --max-time 9 --max-filesize 65536 --retry 0 -o '+dir+'/reply';
		if (payload) {
			db.save(dir+'/body',payload);
			cmd += ' -H "Content-Type: application/json" --data-binary @'+dir+'/body';
		} else cmd += family == 4 ? ' -4' : ' -6';
		let pipe = fs.popen(cmd+' --config - 2>/dev/null','w');
		if (pipe) {
			pipe.write('url = "' + url + '"\n');
			let code = pipe.close();
			if (code === 0)
				result = { status:'response', raw:fs.readfile(dir+'/reply',65536) || '' };
			else if (code == 28 || code == 52 || code == 56)
				result = { status:'unknown', detail:'timeout' };
			else if (code == 60 || code == 77 || code == 35)
				result.detail = 'tls';
		}
	} catch (ex) { result = { status:'failure', detail:'storage' }; }
	for (let file in ['body','body.new','reply']) fs.unlink(dir+'/'+file);
	fs.rmdir(dir);
	return result;
}

function classify(reply) {
	if (reply.status != 'response') return reply;
	let data;
	try { data = json(reply.raw); } catch (e) { return {status:'unknown',detail:'response'}; }
	if (data?.ok === true) return { status:'sent' };
	if (data?.error_code == 429)
		return { status:'failure', detail:'limited', wait:max(1, int(data.parameters?.retry_after) || 30) };
	let reason = { '400':'chat', '401':'token', '403':'forbidden', '404':'token' };
	return { status:'failure', detail:reason[data?.error_code] || 'response' };
}

function send(cfg, message) {
	let secret = db.token();
	if (!db.validToken(secret) || !cfg.chat_id) return { status:'failure', detail:'settings' };
	if (length(message) > 4096) return { status:'failure', detail:'length' };
	if (db.read(db.run+'/rate',0)>time()) return { status:'failure',detail:'limited' };
	let result = classify(request('https://api.telegram.org/bot'+secret+'/sendMessage',null,
		{chat_id:cfg.chat_id,text:message}));
	if (result.wait) db.save(db.run+'/rate',time()+result.wait);
	return result;
}

function external(provider, family) {
	let url = provider == 'ipify' ? (family == 4 ? 'https://api.ipify.org' : 'https://api6.ipify.org') :
		provider == 'ifconfig' ? 'https://ifconfig.co/ip' : null;
	if (!url) return null;
	let r = request(url, family);
	return r.status == 'response' ? engine.address(trim(r.raw), family) : null;
}
return { send, external, classify };

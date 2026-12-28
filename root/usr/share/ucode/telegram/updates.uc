'use strict';

const fs = require('fs');
const db = require('telegram.storage');
const stateFile = db.run+'/update';
const app = '/usr/share/telegram-bot/';

function valid(version) {
	return type(version)=='string' && length(version)<56 && !match(version,/[[:cntrl:]]/) &&
	       !!match(version,/^[0-9]+[.][0-9]+[.][0-9]+-r[0-9]+$/);
}

function status() {
	let s = db.read(stateFile,{state:'idle'});
	let current = trim(fs.readfile(app+'version') || '');
	if (s.current != current) {
		if (s.state=='installing' && s.latest==current)
			return { current, latest:current, state:'installed' };
		return { current, state:'idle' };
	}
	if ((s.state=='checking' || s.state=='installing') && time()-s.time>240)
		return { current, state:'error', reason:'timeout' };
	return s;
}

function start(action, version) {
	db.init();
	return db.locked('update-start', function() {
		let s = status();
		if (s.state=='checking' || s.state=='installing') return {error:'busy'};
		if (action=='install' && (s.state!='available' || !valid(version) || version!=s.latest))
			return {error:'changed'};
		s.state = action=='install' ? 'installing' : 'checking';
		s.time = time();
		delete s.reason;
		db.save(stateFile,s);
		// Neither a URL nor a shell fragment is accepted over ubus.
		let rc = system(['/bin/sh','-c',
			'/usr/bin/ucode /usr/share/telegram-bot/update.uc </dev/null >/dev/null 2>&1 &']);
		if (rc != 0) {
			db.save(stateFile,{current:s.current,state:'error',reason:'service'});
			return {error:'service'};
		}
		return {ok:true,update:s};
	});
}

function run() {
	db.locked('update-worker', function() {
		let s = status(), code = 1;
		if (s.state=='checking') {
			let fh = fs.popen('/bin/sh /usr/share/telegram-bot/install.sh --check','r');
			if (fh) {
				s.latest = trim(fh.read('all') || '');
				code = fh.close();
				if (!valid(s.latest)) {
					delete s.latest;
					if (code==0 || code==20) code = 13;
				}
			}
			s.state = code==0 ? 'available' : code==20 ? 'current' : 'error';
		} else if (s.state=='installing' && valid(s.latest)) {
			code = system(['/bin/sh',app+'install.sh','--upgrade',s.latest]);
			s.state = code==0 ? 'installed' : 'error';
			if (code==0) s.current = s.latest;
		} else return;
		s.time = time();
		if (s.state=='error')
			s.reason = ({'10':'firmware','11':'conflict','12':'download','13':'manifest',
				'14':'changed','15':'verification','16':'install'})[code] || 'internal';
		db.save(stateFile,s);
	});
}

return {status,start,run};

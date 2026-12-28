'use strict';

const db = require('telegram.storage');

function timestamp(epoch) {
	let d = localtime(epoch);
	return sprintf('%04d-%02d-%02d %02d:%02d:%02d', d.year,d.mon,d.mday,d.hour,d.min,d.sec);
}

function catalog(code) {
	let en = db.read(db.locales+'en.json', {});
	let exists = index(map(db.languages(), l=>l.code), code) >= 0;
	let dict = exists && code != 'en' ? db.read(db.locales+code+'.json', {}) : en;
	return { en, dict };
}

function fields(str) {
	let names = [];
	replace(str, /\{([a-z]+)\}/g, (m,k) => { push(names,k); return m; });
	return join(',',sort(names));
}

function format(c, event, router, stamp) {
	let d = { ...(event.data || {}) }, k = event.kind;
	d.router = router;
	let lang = c.dict;
	function render(key, args) {
		let t = lang[key];
		if (!t || fields(t) != fields(c.en[key])) die('Missing translation');
		return replace(t, /\{([a-z]+)\}/g, (m,name) => args[name] ?? '-');
	}
	function body() {
		if (k == 'ip') return render(d.source == 'interface' ? 'ip_interface' : 'ip_public',d);
		if (k == 'daily') {
			d.network = '';
			for (let row in d.ips)
				d.network += '\n' + render(row.source == 'interface' ? 'interface' : 'public',
					{ family:row.family, ip:row.value || render('unknown',{}) });
			d.visible = event.data.visible ?? render('unknown',{});
			return render(k,d);
		}
		if (k != 'initial') return render(k,d);
		let message = render(d.count == 1 ? 'initial_one' : 'initial',d), n = 0;
		for (let id in sort(keys(d.hosts))) {
			let host = d.hosts[id];
			let row = '\n• ' + (host.name || id) + ' · ' + (host.ip || '-');
			// ucode counts UTF-8 bytes, which is conservative for Telegram.
			if (length(message) + length(row) > 3650) break;
			message += row;
			n++;
		}
		if (n < d.count) message += '\n' + render('more',{ count:d.count-n });
		return message;
	}
	function message() {
		let time = timestamp(stamp);
		let date = render('timestamp', {
			year:substr(time,0,4),month:substr(time,5,2),day:substr(time,8,2),
			hour:substr(time,11,2),minute:substr(time,14,2),second:substr(time,17,2)
		});
		return router + ' · ' + date + '\n' + body();
	}
	try { return message(); }
	catch (e) { lang = c.en; return message(); }
}

return { format, catalog, timestamp };

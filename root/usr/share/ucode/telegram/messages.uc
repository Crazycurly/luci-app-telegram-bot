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

function pages(c, event, router, stamp) {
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
	function reportPages(header, stats) {
		let rows = d.devices || [], heading = render('device_list',{count:length(rows)});
		let first = stats + '\n\n' + heading, page = first, chunks = [];
		// Reserve room for a numbered header. A whole row moves to the next
		// page, so a UTF-8 name and its addresses always stay together.
		let budget = 4096 - length(header) - 24;
		let markers = {online:'🟢',offline:'🔴',unknown:'⚪'};
		for (let status in ['online','offline','unknown']) {
			let label = render('status_'+status,{});
			for (let device in rows) {
				if (device.status!=status) continue;
				let name = device.alias || device.name || render('unnamed',{});
				let line = markers[status] + (device.track ? ' ★ ' : ' ') +
					render('device_row',{ name:replace(name,/[[:cntrl:]]/g,' '), status:label,
						ip:device.ip || '—', mac:device.mac });
				if (length(page)+1+length(line)>budget) {
					push(chunks,page);
					page = heading;
				}
				page += '\n' + line;
			}
		}
		push(chunks,page);
		let count = length(chunks);
		return map(chunks,(chunk,i) => header + (count>1 ? ' · '+(i+1)+'/'+count : '') + '\n' + chunk);
	}
	function message() {
		let time = timestamp(stamp);
		let date = render('timestamp', {
			year:substr(time,0,4),month:substr(time,5,2),day:substr(time,8,2),
			hour:substr(time,11,2),minute:substr(time,14,2),second:substr(time,17,2)
		});
		let prefix = event.sample ? render('test_label',{}) + ' ' : '';
		let header = prefix + router + ' · ' + date;
		return k=='daily' ? reportPages(header,body()) : [header + '\n' + body()];
	}
	try { return message(); }
	catch (e) { lang = c.en; return message(); }
}

function format(c, event, router, stamp) {
	return join('\n',pages(c,event,router,stamp));
}

return { format, pages, catalog, timestamp };

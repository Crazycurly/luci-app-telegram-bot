'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

// This dictionary lives in the view module, outside LuCI's shared catalog.
const uiCatalogs = /* @telegram-ui */ {};
const uiKey = 'luci.telegram-bot.ui-language';
const uiCodes = Object.keys(uiCatalogs);
let preferred = '';
try { preferred = localStorage.getItem(uiKey) || ''; } catch (e) {}
if (!uiCodes.includes(preferred)) preferred = '';
const requested = (preferred || document.documentElement.lang || 'en').replace(/_/g,'-').toLowerCase();
const language = uiCodes.find(code=>code.toLowerCase()===requested) ||
	uiCodes.find(code=>code.toLowerCase()===requested.split('-')[0]) || 'en';
const dictionary = uiCatalogs[language]?.messages || {};
const tr = key => Object.prototype.hasOwnProperty.call(dictionary,key) ? dictionary[key] : key;

const api = (method, params) => rpc.declare({
	object: 'luci.telegram_bot', method: method, params: params || [], expect: { '': {} }
});
const settings = api('settings'), status = api('status'), inventory = api('devices'), logs = api('logs');
const save = api('save', ['config','token','clear']), test = api('test',['sample']);
const sendReport = api('send_report');
const checkUpdate = api('check_update'), installUpdate = api('install_update', ['version']);
const track = api('set_tracking', ['mac','alias','track']);
const text = s => document.createTextNode(String(s == null ? '' : s));
const kinds = {
	test: tr('Test message'), boot: tr('Router startup'), ip: tr('IP address changes'),
	login: tr('Successful sign-ins'), failures: tr('Repeated sign-in failures'),
	discovery: tr('New device discovery'), new: tr('New device'), initial: tr('Initial device list'),
	tracking: tr('Device status changes'), daily: tr('Daily report'),
	online: tr('Online'), offline: tr('Offline'), service: tr('Service')
};
const rules = ['boot','ip','login','failures','discovery','tracking','daily'];
const sampleNames = {
	...kinds, report:kinds.daily,
	ipv4_interface:tr('Interface IPv4'), ipv4_public:tr('Public IPv4'),
	ipv6_interface:tr('Interface IPv6'), ipv6_public:tr('Public IPv6'),
	login_luci:kinds.login+' · LuCI', login_ssh:kinds.login+' · SSH',
	failures_luci:kinds.failures+' · LuCI', failures_ssh:kinds.failures+' · SSH'
};
function exampleFor(rule,cfg) {
	if (rule==='ip') {
		const family = cfg.ipv4_source==='off' && cfg.ipv6_source!=='off' ? 'ipv6' : 'ipv4';
		return family+(['ipify','ifconfig'].includes(cfg[family+'_source'])?'_public':'_interface');
	}
	return {login:'login_luci',failures:'failures_ssh',discovery:'new',tracking:'offline'}[rule] || rule;
}
const result = {
	sent: tr('Accepted by Telegram'), pending: tr('Sending…'), failure: tr('Failed'),
	unknown: tr('Delivery unconfirmed')
};
const errors = {
	settings: tr('Save a valid bot token and chat ID first.'),
	token: tr('Check the bot token.'), chat: tr('Check the destination chat and start the bot first.'),
	forbidden: tr('The bot cannot post to this chat.'),
	network: tr('Network unreachable. Check DNS and the WAN connection.'),
	timeout: tr('No confirmation received. The event will not be resent.'),
	tls: tr('Check the router clock and trusted certificates.'),
	limited: tr('Telegram rate limit reached.'),
	storage: tr('Local storage unavailable.'), response: tr('Unexpected Telegram response.'),
	ip_source: tr('Address source unavailable. Keeping the previous address.'),
	lan: tr('LAN data unavailable. Check the network name.'),
	probe: tr('Device check unavailable. Check interface and permissions.'),
	log_source: tr('System log unavailable.'), length: tr('Message too long.'),
	device: tr('Check the MAC address and device alias.'),
	locale: tr('Language unavailable. Using English.'),
	write: tr('Could not save settings.'), service: tr('Could not apply service settings.'),
	sample: tr('Unknown test notification.'), busy: tr('Service busy.'), internal: tr('Internal error.')
};

function date(t) {
	return t ? new Date(t*1000).toLocaleString(language) : '—';
}
function button(title, callback, primary) {
	const b = E('button', { type:'button', class:'btn cbi-button '+(primary?'cbi-button-apply':'cbi-button-action') }, text(title));
	b.addEventListener('click', async () => {
		b.disabled = true;
		try { await callback(); }
		catch (e) { ui.addNotification(null, E('p', {}, text(tr('Unable to complete the request.'))), 'error'); }
		finally { b.disabled = false; }
	});
	return b;
}
function notice(message, error) {
	ui.addNotification(null, E('p',{},text(message)), error ? 'error' : 'info');
}
function table(labels, rows, empty) {
	const head = E('tr', {class:'tr table-titles'}, labels.map(s=>E('th',{class:'th'},text(s))));
	const body = rows.length ? rows.map(cells=>E('tr',{class:'tr'},cells.map((v,i)=>
		E('td',{class:'td','data-title':labels[i]},typeof v==='object' ? v : text(v))))) :
		[E('tr',{class:'tr placeholder'},E('td',{class:'td',colspan:labels.length},text(empty)))];
	return E('table',{class:'table'},[E('thead',{},head),E('tbody',{},body)]);
}

return view.extend({
	handleSaveApply: null, handleSave: null, handleReset: null,
	load() { return Promise.all([settings(),status(),inventory(),logs()]); },
	render([data, health, clients, history]) {
		const cfg = data.config, inputs = {}, labels = {}, groups = {};
		const canEdit = L.hasViewPermission();
		const root = E('div',{class:'cbi-map tg-view'});
		let page = 0, dirty = false, tokenSet = data.token_set;
		const titles = [tr('Settings'),tr('Alerts'),tr('Devices'),tr('Log'),tr('Updates')];
		const state = E('span',{'aria-live':'polite'});
		const lastTest = E('span',{'aria-live':'polite'});
		const testRows = new Map(), testButtons = [];
		let sending = false;
		const tabs = E('ul',{class:'cbi-tabmenu'});
		const panels = titles.map((title,i)=>{
			const link=E('a',{href:'#',click:ev=>{ev.preventDefault();select(i);}},text(title));
			tabs.appendChild(E('li',{},link));
			return E('div',{class:'cbi-section tg-panel'});
		});
		const saveBar = E('div',{class:'cbi-page-actions'});
		function select(i) {
			page = i;
			panels.forEach((box,n)=>{
				box.style.display = n==i ? '' : 'none';
				tabs.children[n].className = i==n ? 'cbi-tab' : 'cbi-tab-disabled';
				tabs.children[n].firstChild.setAttribute('aria-current', i==n?'page':'false');
			});
			saveBar.style.display = canEdit && i<2 ? '' : 'none';
			if (i==2) refreshDevices();
			if (i==3) logs().then(data=>{history=data; refreshLog();})
				.catch(()=>notice(tr('Unable to complete the request.'),true));
		}
		root.appendChild(E('style',{},text(
			'.tg-view .cbi-tabmenu{display:flex;flex-wrap:wrap}.tg-view .tg-head{display:flex;align-items:center;justify-content:space-between;gap:1rem;flex-wrap:wrap;margin-bottom:1rem}'+
			'.tg-view .tg-head h2{margin:0}.tg-view .tg-meta{font-size:.9em;opacity:.8;overflow-wrap:anywhere}'+
			'.tg-view .tg-good{color:#168452;font-weight:600}.tg-view .tg-bad{color:#cc6328;font-weight:600}'+
			'.tg-view .tg-panel{overflow:auto}.tg-view .tg-panel h3{margin-top:1em}'+
			'.tg-view .tg-panel input:not([type=checkbox]),.tg-view .tg-panel select{max-width:100%;min-width:9rem}'+
			'.tg-view .tg-check{display:flex;align-items:center;gap:.5em}.tg-view .tg-tools{display:flex;flex-wrap:wrap;gap:.75em;align-items:center;margin:1em 0}'+
			'.tg-view .tg-panel .td{overflow-wrap:anywhere}'+
			'.tg-view .tg-language,.tg-view .tg-rule,.tg-view .tg-schedule{display:flex;align-items:center;gap:.6rem;flex-wrap:wrap}'+
			'.tg-view .tg-language select{min-width:0;max-width:100%}'+
			'.tg-view .tg-rule input[type=checkbox]{margin:0 .5rem 0 0}.tg-view .tg-rule .btn,.tg-view .tg-schedule .btn{margin:0}'+
			'.tg-view .tg-head .tg-language{margin:0}.tg-view .tg-feedback:not(:empty){display:block;margin:.4rem 0}')));
		const picker = E('select',{class:'cbi-input-select',id:'tg-ui-language'},[
			E('option',{value:''},text(tr('Follow LuCI'))),
			...uiCodes.map(code=>E('option',{value:code},text(uiCatalogs[code].name)))
		]);
		picker.value = preferred;
		picker.addEventListener('change',()=>{
			if (dirty) {
				picker.value = preferred;
				return notice(tr('Save changes before switching languages.'),true);
			}
			try { localStorage.setItem(uiKey,picker.value); }
			catch (e) {
				picker.value = preferred;
				return notice(tr('Browser storage unavailable.'),true);
			}
			window.location.reload();
		});
		root.lang = language;
		root.appendChild(E('div',{class:'tg-head'},[
			E('h2',{},text(tr('Telegram Notifications'))),state,
			E('label',{class:'tg-language',for:'tg-ui-language'},[text(tr('App language')),picker])
		]));
		root.appendChild(tabs);
		for (const box of panels) root.appendChild(box);
		root.appendChild(saveBar);
		function field(i,key,title,kind,extra,desc) {
			const id = 'tg-'+key;
			const input = kind==='select'
				? E('select',{id,class:'cbi-input-select'},extra.map(p=>E('option',{value:p[0]},text(p[1]))))
				: E('input',Object.assign({id,type:kind,class:kind==='checkbox'?'cbi-input-checkbox':'cbi-input-text'},extra||{}));
			if (kind==='checkbox') input.checked = cfg[key]==='1';
			else if (cfg[key]!=null) input.value = cfg[key];
			input.disabled = !canEdit;
			input.addEventListener('input',()=>{dirty=true;});
			input.addEventListener('change',()=>{dirty=true;visibility();});
			inputs[key]=input;
			labels[key]=title;
			const body=E('div',{class:'cbi-value-field'},input);
			if (desc) body.appendChild(E('div',{class:'cbi-value-description'},text(desc)));
			const row=E('div',{class:'cbi-value'},[E('label',{class:'cbi-value-title',for:id},text(title)),body]);
			groups[key]=row;
			panels[i].appendChild(row);
			return input;
		}
		function visibility() {
			for (const f of ['ipv4','ipv6'])
				groups[f+'_interface'].style.display = inputs[f+'_source'].value==='interface'?'':'none';
			groups.ip_interval.style.display = ['ipv4','ipv6'].some(f=>['ipify','ifconfig'].includes(inputs[f+'_source'].value))?'':'none';
			groups.clear.style.display = tokenSet?'':'none';
			inputs.token.disabled = !canEdit || inputs.clear.checked;
		}

		field(0,'enabled',tr('Enable notifications'),'checkbox');
		field(0,'name',tr('Router name'),'text',{maxlength:80,placeholder:tr('Use hostname')});
		const token = field(0,'token',tr('Bot token'),'password',{autocomplete:'new-password',maxlength:150},
			tr('Leave blank to keep the saved token.'));
		token.placeholder = tokenSet ? tr('Configured · Hidden') : tr('Not configured');
		field(0,'clear',tr('Remove saved token'),'checkbox',null,tr('Disable notifications before removing the token.'));
		field(0,'chat_id',tr('Chat ID'),'text',{maxlength:20,placeholder:'-1001234567890'},
			tr('One private chat or group. All members will see sign-in sources and device addresses.'));
		field(0,'notification_locale',tr('Alert language'),'select',data.languages.map(l=>[l.code,l.name]),
			tr('All Telegram messages use this language, independently of LuCI.'));
		if (!inputs.notification_locale.value) inputs.notification_locale.value='en';
		function showTest(t) {
			sending = t.result==='pending';
			for (const btn of testButtons) btn.disabled = sending;
			const description = t.time ? [sampleNames[t.sample] || kinds.test, date(t.time),
				result[t.result], t.total && t.sent+'/'+t.total, errors[t.detail]].filter(Boolean).join(' · ') : '';
			lastTest.textContent = t.time ? (t.sample==='report' ? tr('Manual send') : tr('Last test'))+' · '+description : '';
			for (const [rule,output] of testRows) {
				const id = exampleFor(rule,cfg);
				output.textContent = id===t.sample ? description : '';
				output.className = 'tg-feedback tg-meta '+(sending ? '' : t.result==='sent'?'tg-good':'tg-bad');
			}
		}
		function sendButton(title, label, rule) {
			const btn = E('button',{type:'button',class:'btn cbi-button cbi-button-action',
				'aria-label':label},text(title));
			testButtons.push(btn);
			btn.addEventListener('click',async()=>{
				if (dirty) return notice(tr('Save changes before sending.'),true);
				if (sending) return;
				const id = exampleFor(rule,cfg);
				showTest({time:Date.now()/1000,result:'pending',sample:id});
				try {
					const r = rule==='report' ? await sendReport() : await test(id);
					if (r.ok) return showTest(r.test);
					showTest({});
					notice(errors[r.error] || errors.internal,true);
				} catch (e) {
					showTest({});
					notice(tr('Unable to complete the request.'),true);
				}
			});
			return btn;
		}
		const tools = E('div',{class:'tg-tools'});
		if (canEdit) tools.appendChild(sendButton(tr('Send test message'),tr('Send test message'),'test'));
		tools.appendChild(lastTest);
		panels[0].appendChild(tools);
		panels[0].appendChild(E('p',{class:'tg-meta'},text(tr('Failed alerts are logged locally and never resent.'))));

		function addSendAction(input,rule) {
			if (!canEdit) return;
			const live = rule==='report', title = live ? tr('Send now') : tr('Send test');
			const body = input.parentNode, controls = E('div',{class:live?'tg-schedule':'tg-rule'});
			controls.append(input,sendButton(title,title+' · '+sampleNames[rule],rule));
			const output = E('span',{'aria-live':'polite'});
			testRows.set(rule,output);
			body.append(controls,output);
			if (live) body.appendChild(E('div',{class:'cbi-value-description'},
				text(tr('Sends the complete device list, including names, IPs and MAC addresses, to the saved chat. The schedule stays unchanged.'))));
		}
		for (const k of rules)
			addSendAction(field(1,k,kinds[k],'checkbox'),k);
		panels[1].appendChild(E('h3',{},text(tr('Address sources'))));
		for (const f of ['ipv4','ipv6']) {
			const label=f==='ipv4'?'IPv4':'IPv6';
			field(1,f+'_source',label,'select',[['off',tr('Off')],['interface',tr('Local interface')],
				['ipify','ipify.org'],['ifconfig','ifconfig.co']]);
			field(1,f+'_interface',label+' '+tr('Network'),'text',{maxlength:32,pattern:'[a-zA-Z0-9_]{1,32}'});
		}
		field(1,'ip_interval',tr('External lookup interval (seconds)'),'number',{min:60,max:86400},
			tr('An external provider sees your public IP. No bot credentials are sent.'));
		panels[1].appendChild(E('h3',{},text(tr('Detection and schedule'))));
		field(1,'lan',tr('LAN network'),'text',{maxlength:32,pattern:'[a-zA-Z0-9_]{1,32}'});
		field(1,'check_interval',tr('Device check interval (seconds)'),'number',{min:5,max:3600},
			tr('The first missed response triggers an alert. Sleeping devices may appear offline.'));
		field(1,'threshold',tr('Failed attempts'),'number',{min:1,max:100});
		field(1,'window_seconds',tr('Sign-in window (seconds)'),'number',{min:10,max:86400},
			tr('Counted separately for each service and source IP.'));
		addSendAction(field(1,'daily_time',tr('Report time (router time)'),'time',{}),'report');
		visibility();

		if (canEdit) saveBar.appendChild(button(tr('Save & Apply'),async()=>{
			const payload={};
			for (const key of Object.keys(cfg)) {
				const el=inputs[key];
				if (!el) continue;
				payload[key]=el.type==='checkbox' ? (el.checked?'1':'0') : el.value.trim();
			}
			const r=await save(payload,token.value.trim(),inputs.clear.checked);
			if (!r.ok) {
				if (groups[r.error]) {
					select(panels[0].contains(groups[r.error])?0:1);
					inputs[r.error].focus();
				}
				return notice(errors[r.error] || (labels[r.error] ? tr('Invalid setting')+' · '+labels[r.error] : errors.internal),true);
			}
			tokenSet = !inputs.clear.checked && !!(tokenSet || token.value.trim());
			token.value=''; inputs.clear.checked=false; dirty=false;
			token.placeholder=tokenSet?tr('Configured · Hidden'):tr('Not configured');
			Object.assign(cfg,payload);
			visibility();
			notice(tr('Settings saved.'));
		},true));
		function refreshDevices() {
			const box=panels[2];
			const rows=clients.devices.map(c=>{
				const alias=E('input',{type:'text',value:c.alias || '',maxlength:80,'aria-label':tr('Alias')+' '+c.mac});
				const enabled=E('input',{type:'checkbox','aria-label':tr('Track')+' '+c.mac});
				enabled.checked=c.track;
				alias.disabled=enabled.disabled=!canEdit;
				const info=E('div',{},[E('strong',{},text(c.name || c.mac)),E('div',{class:'tg-meta'},text(c.mac)),E('div',{class:'tg-meta'},text(c.ip || '—'))]);
				const statusText=E('div',{},[E('span',{class:c.status==='online'?'tg-good':c.status==='offline'?'tg-bad':''},
					text(kinds[c.status] || tr('Unavailable'))),E('div',{class:'tg-meta'},text(date(c.checked)))]);
				const apply=button(tr('Save'),async()=>{
					if (dirty) return notice(tr('Save changes in Settings first.'),true);
					const r=await track(c.mac,alias.value.trim(),enabled.checked);
					if (!r.ok) return notice(errors[r.error]||errors.internal,true);
					c.alias=alias.value.trim();c.track=enabled.checked;
					notice(tr('Device saved.'));
				});
				return [info,statusText,alias,enabled,canEdit?apply:'—'];
			});
			box.replaceChildren(E('div',{class:'tg-tools'},[button(tr('Refresh'),async()=>{
				clients=await inventory();refreshDevices();
			}),E('span',{class:'tg-meta'},text(tr('Tracking is on by default. To stop status alerts for a device, clear Track and save that row.')))]),
				table([tr('Device'),tr('Status'),tr('Alias'),tr('Track'),tr('Action')],rows,tr('No devices recorded yet.')));
		}
		function refreshLog() {
			panels[3].replaceChildren(table([tr('Time'),tr('Event'),tr('Result'),tr('Details')],
				history.entries.map(e=>[date(e.time),kinds[e.kind] || e.kind,
					E('span',{class:e.result==='sent'?'tg-good':'tg-bad'},text(result[e.result] || e.result)),
					[e.kind==='test' ? sampleNames[e.label] : e.kind==='daily' && e.label==='manual' ? tr('Manual send') : e.label,errors[e.detail]].filter(Boolean).join(' · ') ]),tr('No events recorded yet.')));
		}
		const updateBox=panels[4];
		const updateLabels={
			idle:tr('Check GitHub for a new release.'),
			checking:tr('Checking for updates…'),
			current:tr('No newer version available.'),
			available:tr('A new version is available.'),
			installing:tr('Verifying and installing the update…'),
			installed:tr('Update installed. Refresh LuCI to load the new version.')
		};
		const updateErrors={
			firmware:tr('OpenWrt 25.12 is required.'),
			conflict:tr('A different signing key is registered. Check the project key before continuing.'),
			download:tr('Download failed. Check the router clock and access to GitHub.'),
			manifest:tr('Invalid release information.'),
			changed:tr('The selected release has changed. Check again.'),
			verification:tr('Package verification failed. Update cancelled.'),
			install:tr('Installation failed. Check storage and package dependencies.'),
			timeout:tr('Update timed out. Refresh to check the installed version.')
		};
		const updateSummary=E('p',{'aria-live':'polite'});
		const versions=E('div',{class:'tg-tools'});
		const actions=E('div',{class:'tg-tools'});
		let latest='';
		const check=button(tr('Check for updates'),async()=>startUpdate(false));
		const install=button(tr('Install update'),async()=>startUpdate(true),true);
		if (canEdit) actions.append(check,install);
		updateBox.append(
			E('h3',{},text(tr('Software updates'))),versions,updateSummary,actions,
			E('p',{class:'tg-meta'},text(tr('Only releases signed by this project can be installed. Settings and tracked devices are preserved. The service may restart briefly.'))),
			E('a',{href:'https://github.com/Crazycurly/luci-app-telegram-bot/releases',target:'_blank',rel:'noopener noreferrer'},text(tr('View release notes')))
		);
		async function startUpdate(apply) {
			if (apply && dirty) return notice(tr('Save changes in Settings first.'),true);
			const r=apply ? await installUpdate(latest) : await checkUpdate();
			if (!r.ok) return notice(updateErrors[r.error] || errors[r.error] || errors.internal,true);
			showUpdate(r.update);
		}
		function showUpdate(u) {
			if (!u) return;
			latest=u.latest || '';
			versions.textContent=[tr('Installed version')+' '+(u.current || '—'),
				latest && tr('Latest release')+' '+latest,
				u.time && date(u.time)].filter(Boolean).join(' · ');
			const busy=u.state==='checking' || u.state==='installing';
			check.style.display=busy?'none':'';
			install.style.display=u.state==='available' && latest?'':'none';
			updateSummary.textContent=updateLabels[u.state] || updateErrors[u.reason] || errors[u.reason] || errors.internal;
			updateSummary.className=u.state==='error'?'tg-bad':u.state==='installed'?'tg-good':'';
		}
		function showStatus(s) {
			showUpdate(s.update);
			state.textContent=s.running?tr('Running'):tr('Stopped');
			state.className=s.running?'tg-good':'tg-meta';
			if (s.running && !s.available) state.textContent+=' · '+errors.lan;
			if (s.locale_warning) state.textContent+=' · '+errors.locale;
			showTest(s.test || {});
		}
		showStatus(health);
		select(0);
		poll.add(async()=>{
			showStatus(await status());
			if (page===3) {history=await logs(); refreshLog();}
		},5);
		return root;
	}
});

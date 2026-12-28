'use strict';
'require view';
'require rpc';
'require ui';
'require poll';

const api = (method, params) => rpc.declare({
	object: 'luci.telegram_bot', method: method, params: params || [], expect: { '': {} }
});
const settings = api('settings'), status = api('status'), inventory = api('devices'), logs = api('logs');
const save = api('save', ['config','token','clear']), test = api('test');
const checkUpdate = api('check_update'), installUpdate = api('install_update', ['version']);
const track = api('set_tracking', ['mac','alias','track']);
const text = s => document.createTextNode(String(s == null ? '' : s));
const kinds = {
	test: _('Test message'), boot: _('Router startup'), ip: _('IP address changes'),
	login: _('Successful sign-ins'), failures: _('Repeated sign-in failures'),
	discovery: _('New device discovery'), new: _('New device'), initial: _('Initial device list'),
	tracking: _('Device status changes'), daily: _('Daily report'),
	online: _('Online'), offline: _('Offline'), service: _('Service')
};
const result = {
	sent: _('Accepted by Telegram'), pending: _('Sending…'), failure: _('Failed'),
	unknown: _('Delivery unconfirmed')
};
const errors = {
	settings: _('Save a valid bot token and chat ID first.'),
	token: _('Check the bot token.'), chat: _('Check the destination chat and start the bot first.'),
	forbidden: _('The bot cannot post to this chat.'),
	network: _('Network unreachable. Check DNS and the WAN connection.'),
	timeout: _('No confirmation received. The event will not be resent.'),
	tls: _('Check the router clock and trusted certificates.'),
	limited: _('Telegram rate limit reached.'),
	storage: _('Local storage unavailable.'), response: _('Unexpected Telegram response.'),
	ip_source: _('Address source unavailable. Keeping the previous address.'),
	lan: _('LAN data unavailable. Check the network name.'),
	probe: _('Device check unavailable. Check interface and permissions.'),
	log_source: _('System log unavailable.'), length: _('Message too long.'),
	device: _('Check the MAC address and device alias.'),
	locale: _('Language unavailable. Using English.'),
	write: _('Could not save settings.'), service: _('Could not apply service settings.'),
	busy: _('Service busy.'), internal: _('Internal error.')
};

function date(t) {
	return t ? new Date(t*1000).toLocaleString(document.documentElement.lang || undefined) : '—';
}
function button(title, callback, primary) {
	const b = E('button', { type:'button', class:'btn cbi-button '+(primary?'cbi-button-apply':'cbi-button-action') }, text(title));
	b.addEventListener('click', async () => {
		b.disabled = true;
		try { await callback(); }
		catch (e) { ui.addNotification(null, E('p', {}, text(_('Unable to complete the request.'))), 'error'); }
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
		const titles = [_('Settings'),_('Alerts'),_('Devices'),_('Log'),_('Updates')];
		const state = E('span',{'aria-live':'polite'});
		const lastTest = E('span',{'aria-live':'polite'});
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
			if (i==3) refreshLog();
		}
		root.appendChild(E('style',{},text(
			'.tg-view .cbi-tabmenu{display:flex;flex-wrap:wrap}.tg-view .tg-head{display:flex;align-items:center;justify-content:space-between;gap:1rem;flex-wrap:wrap;margin-bottom:1rem}'+
			'.tg-view .tg-head h2{margin:0}.tg-view .tg-meta{font-size:.9em;opacity:.8;overflow-wrap:anywhere}'+
			'.tg-view .tg-good{color:#168452;font-weight:600}.tg-view .tg-bad{color:#cc6328;font-weight:600}'+
			'.tg-view .tg-panel{overflow:auto}.tg-view .tg-panel h3{margin-top:1em}'+
			'.tg-view .tg-panel input:not([type=checkbox]),.tg-view .tg-panel select{max-width:100%;min-width:9rem}'+
			'.tg-view .tg-check{display:flex;align-items:center;gap:.5em}.tg-view .tg-tools{display:flex;flex-wrap:wrap;gap:.75em;align-items:center;margin:1em 0}'+
			'.tg-view .tg-panel .td{overflow-wrap:anywhere}')));
		root.appendChild(E('div',{class:'tg-head'},[E('h2',{},text(_('Telegram Notifications'))),state]));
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

		field(0,'enabled',_('Enable notifications'),'checkbox');
		field(0,'name',_('Router name'),'text',{maxlength:80,placeholder:_('Use hostname')});
		const token = field(0,'token',_('Bot token'),'password',{autocomplete:'new-password',maxlength:150},
			_('Leave blank to keep the saved token.'));
		token.placeholder = tokenSet ? _('Configured · Hidden') : _('Not configured');
		field(0,'clear',_('Remove saved token'),'checkbox',null,_('Disable notifications before removing the token.'));
		field(0,'chat_id',_('Chat ID'),'text',{maxlength:20,placeholder:'-1001234567890'},
			_('One private chat or group. All members will see sign-in sources and device addresses.'));
		field(0,'notification_locale',_('Alert language'),'select',data.languages.map(l=>[l.code,l.name]),
			_('All Telegram messages use this language, independently of LuCI.'));
		if (!inputs.notification_locale.value) inputs.notification_locale.value='en';
		const tools = E('div',{class:'tg-tools'});
		if (canEdit) tools.appendChild(button(_('Send test message'),async()=>{
			if (dirty) return notice(_('Save changes before testing.'),true);
			const r=await test();
			if (!r.ok) return notice(errors[r.error] || errors.internal,true);
			lastTest.textContent=result.pending;
		}));
		tools.appendChild(lastTest);
		panels[0].appendChild(tools);
		panels[0].appendChild(E('p',{class:'tg-meta'},text(_('Failed alerts are logged locally and never resent.'))));

		for (const k of ['boot','ip','login','failures','discovery','tracking','daily'])
			field(1,k,kinds[k],'checkbox');
		panels[1].appendChild(E('h3',{},text(_('Address sources'))));
		for (const f of ['ipv4','ipv6']) {
			const label=f==='ipv4'?'IPv4':'IPv6';
			field(1,f+'_source',label,'select',[['off',_('Off')],['interface',_('Local interface')],
				['ipify','ipify.org'],['ifconfig','ifconfig.co']]);
			field(1,f+'_interface',label+' '+_('Network'),'text',{maxlength:32,pattern:'[a-zA-Z0-9_]{1,32}'});
		}
		field(1,'ip_interval',_('External lookup interval (seconds)'),'number',{min:60,max:86400},
			_('An external provider sees your public IP. No bot credentials are sent.'));
		panels[1].appendChild(E('h3',{},text(_('Detection and schedule'))));
		field(1,'lan',_('LAN network'),'text',{maxlength:32,pattern:'[a-zA-Z0-9_]{1,32}'});
		field(1,'check_interval',_('Device check interval (seconds)'),'number',{min:5,max:3600},
			_('The first missed response triggers an alert. Sleeping devices may appear offline.'));
		field(1,'threshold',_('Failed attempts'),'number',{min:1,max:100});
		field(1,'window_seconds',_('Sign-in window (seconds)'),'number',{min:10,max:86400},
			_('Counted separately for each service and source IP.'));
		field(1,'daily_time',_('Report time (router time)'),'time',{});
		visibility();

		if (canEdit) saveBar.appendChild(button(_('Save & Apply'),async()=>{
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
				return notice(errors[r.error] || (labels[r.error] ? _('Invalid setting')+' · '+labels[r.error] : errors.internal),true);
			}
			tokenSet = !inputs.clear.checked && !!(tokenSet || token.value.trim());
			token.value=''; inputs.clear.checked=false; dirty=false;
			token.placeholder=tokenSet?_('Configured · Hidden'):_('Not configured');
			Object.assign(cfg,payload);
			visibility();
			notice(_('Settings saved.'));
		},true));
		function refreshDevices() {
			const box=panels[2];
			const rows=clients.devices.map(c=>{
				const alias=E('input',{type:'text',value:c.alias || '',maxlength:80,'aria-label':_('Alias')+' '+c.mac});
				const enabled=E('input',{type:'checkbox','aria-label':_('Track')+' '+c.mac});
				enabled.checked=c.track;
				alias.disabled=enabled.disabled=!canEdit;
				const info=E('div',{},[E('strong',{},text(c.name || c.mac)),E('div',{class:'tg-meta'},text(c.mac)),E('div',{class:'tg-meta'},text(c.ip || '—'))]);
				const statusText=E('div',{},[E('span',{class:c.status==='online'?'tg-good':c.status==='offline'?'tg-bad':''},
					text(kinds[c.status] || _('Unavailable'))),E('div',{class:'tg-meta'},text(date(c.checked)))]);
				const apply=button(_('Save'),async()=>{
					if (dirty) return notice(_('Save changes in Settings first.'),true);
					const r=await track(c.mac,alias.value.trim(),enabled.checked);
					if (!r.ok) return notice(errors[r.error]||errors.internal,true);
					c.alias=alias.value.trim();c.track=enabled.checked;
					notice(_('Device saved.'));
				});
				return [info,statusText,alias,enabled,canEdit?apply:'—'];
			});
			box.replaceChildren(E('div',{class:'tg-tools'},[button(_('Refresh'),async()=>{
				clients=await inventory();refreshDevices();
			}),E('span',{class:'tg-meta'},text(_('Only tracked devices send status alerts.')))]),
				table([_('Device'),_('Status'),_('Alias'),_('Track'),_('Action')],rows,_('No devices recorded yet.')));
		}
		function refreshLog() {
			panels[3].replaceChildren(table([_('Time'),_('Event'),_('Result'),_('Details')],
				history.entries.map(e=>[date(e.time),kinds[e.kind] || e.kind,
					E('span',{class:e.result==='sent'?'tg-good':'tg-bad'},text(result[e.result] || e.result)),
					[e.label,errors[e.detail]].filter(Boolean).join(' · ') ]),_('No events recorded yet.')));
		}
		const updateBox=panels[4];
		const updateLabels={
			idle:_('Check GitHub for a new release.'),
			checking:_('Checking for updates…'),
			current:_('No newer version available.'),
			available:_('A new version is available.'),
			installing:_('Verifying and installing the update…'),
			installed:_('Update installed. Refresh LuCI to load the new version.')
		};
		const updateErrors={
			firmware:_('OpenWrt 25.12 is required.'),
			conflict:_('A different signing key is registered. Check the project key before continuing.'),
			download:_('Download failed. Check the router clock and access to GitHub.'),
			manifest:_('Invalid release information.'),
			changed:_('The selected release has changed. Check again.'),
			verification:_('Package verification failed. Update cancelled.'),
			install:_('Installation failed. Check storage and package dependencies.'),
			timeout:_('Update timed out. Refresh to check the installed version.')
		};
		const updateSummary=E('p',{'aria-live':'polite'});
		const versions=E('div',{class:'tg-tools'});
		const actions=E('div',{class:'tg-tools'});
		let latest='';
		const check=button(_('Check for updates'),async()=>startUpdate(false));
		const install=button(_('Install update'),async()=>startUpdate(true),true);
		if (canEdit) actions.append(check,install);
		updateBox.append(
			E('h3',{},text(_('Software updates'))),versions,updateSummary,actions,
			E('p',{class:'tg-meta'},text(_('Only releases signed by this project can be installed. Settings and tracked devices are preserved. The service may restart briefly.'))),
			E('a',{href:'https://github.com/Crazycurly/luci-app-telegram-bot/releases',target:'_blank',rel:'noopener noreferrer'},text(_('View release notes')))
		);
		async function startUpdate(apply) {
			if (apply && dirty) return notice(_('Save changes in Settings first.'),true);
			const r=apply ? await installUpdate(latest) : await checkUpdate();
			if (!r.ok) return notice(updateErrors[r.error] || errors[r.error] || errors.internal,true);
			showUpdate(r.update);
		}
		function showUpdate(u) {
			if (!u) return;
			latest=u.latest || '';
			versions.textContent=[_('Installed version')+' '+(u.current || '—'),
				latest && _('Latest release')+' '+latest,
				u.time && date(u.time)].filter(Boolean).join(' · ');
			const busy=u.state==='checking' || u.state==='installing';
			check.style.display=busy?'none':'';
			install.style.display=u.state==='available' && latest?'':'none';
			updateSummary.textContent=updateLabels[u.state] || updateErrors[u.reason] || errors[u.reason] || errors.internal;
			updateSummary.className=u.state==='error'?'tg-bad':u.state==='installed'?'tg-good':'';
		}
		function showStatus(s) {
			showUpdate(s.update);
			state.textContent=s.running?_('Running'):_('Stopped');
			state.className=s.running?'tg-good':'tg-meta';
			if (s.running && !s.available) state.textContent+=' · '+errors.lan;
			if (s.locale_warning) state.textContent+=' · '+errors.locale;
			const t=s.test || {};
			lastTest.textContent=t.time ? [_('Last test'), date(t.time),result[t.result],errors[t.detail]].filter(Boolean).join(' · ') : '';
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

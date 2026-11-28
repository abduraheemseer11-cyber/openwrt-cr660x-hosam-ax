'use strict';
'require view';
'require rpc';
'require poll';

var callInfo = rpc.declare({ object: 'system', method: 'info' });
var callBoard = rpc.declare({ object: 'system', method: 'board' });
var callIfaces = rpc.declare({ object: 'network.interface', method: 'dump', expect: { interface: [] } });
var callHints = rpc.declare({ object: 'luci-rpc', method: 'getHostHints' });

function fmtUptime(s) {
	var d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
	return (d ? d + 'd ' : '') + h + 'h ' + m + 'm';
}

function pct(used, total) {
	return total ? Math.round(used * 100 / total) : 0;
}

function card(title, value, sub, color) {
	return E('div', {
		'style': 'flex:1 1 220px;border-radius:12px;padding:16px 18px;color:#fff;' +
			'background:linear-gradient(135deg,' + color + ');box-shadow:0 4px 14px rgba(0,0,0,.15)'
	}, [
		E('div', { 'style': 'opacity:.85;font-size:.9em' }, title),
		E('div', { 'style': 'font-size:1.6em;font-weight:700;margin:4px 0' }, value),
		E('div', { 'style': 'opacity:.85;font-size:.85em' }, sub || '\u00a0')
	]);
}

function build(info, board, ifaces, hints) {
	var mem = info.memory || {};
	var used = (mem.total || 0) - (mem.free || 0) - (mem.buffered || 0) - (mem.cached || 0);
	var load = (info.load || [0, 0, 0]).map(function(l) { return (l / 65535).toFixed(2); }).join(' / ');
	var lanIp = '-';

	for (var i = 0; i < ifaces.length; i++) {
		if (ifaces[i].interface === 'lan' && ifaces[i]['ipv4-address'] && ifaces[i]['ipv4-address'].length) {
			lanIp = ifaces[i]['ipv4-address'][0].address;
			break;
		}
	}

	var hosts = Object.keys(hints || {}).length;

	return E('div', { 'style': 'display:flex;flex-wrap:wrap;gap:16px' }, [
		card(_('Hostname'), board.hostname || '-', board.model || '', '#5e72e4,#825ee4'),
		card(_('Uptime'), fmtUptime(info.uptime || 0), _('Load') + ': ' + load, '#339af0,#1c7ed6'),
		card(_('Memory'), pct(used, mem.total) + '%', Math.round(used / 1048576) + ' / ' + Math.round((mem.total || 0) / 1048576) + ' MB', '#51cf66,#37b24d'),
		card(_('LAN IP'), lanIp, _('Known hosts') + ': ' + hosts, '#ff922b,#f76707')
	]);
}

return view.extend({
	load: function() {
		return Promise.all([callInfo(), callBoard(), callIfaces(), callHints().catch(function() { return {}; })]);
	},

	render: function(data) {
		var holder = E('div', {}, build(data[0], data[1], data[2], data[3]));

		poll.add(function() {
			return Promise.all([callInfo(), callBoard(), callIfaces(), callHints().catch(function() { return {}; })])
				.then(function(d) {
					holder.innerHTML = '';
					holder.appendChild(build(d[0], d[1], d[2], d[3]));
				});
		}, 5);

		return E([
			E('h2', {}, _('Dashboard')),
			holder
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});

'use strict';
'require baseclass';
'require uci';
'require rpc';

var callIfaces = rpc.declare({
	object: 'network.interface',
	method: 'dump',
	expect: { interface: [] }
});

var MODES = {
	pppoe_dial: 'PPPoE Dial-up',
	owifi_Vlan: 'Access Point',
	sender_wds: 'WDS Bridge',
	sender_mesh: 'MESH System'
};

return baseclass.extend({
	title: _('Quicksetup'),

	load: function() {
		return Promise.all([
			uci.load('Quicksetup').catch(function() { return null; }),
			callIfaces().catch(function() { return []; })
		]);
	},

	render: function(data) {
		var mode = uci.get('Quicksetup', 'default', 'set_Settings') || 'owifi_Vlan';
		var lanIp = uci.get('Quicksetup', 'default', 'lan_ipaddr') || '-';
		var ifaces = data[1] || [];

		for (var i = 0; i < ifaces.length; i++) {
			if (ifaces[i].interface === 'lan' && ifaces[i]['ipv4-address'] && ifaces[i]['ipv4-address'].length) {
				lanIp = ifaces[i]['ipv4-address'][0].address;
				break;
			}
		}

		return E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left', 'width': '33%' }, _('Active Mode')),
				E('td', { 'class': 'td left' }, MODES[mode] || mode)
			]),
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left', 'width': '33%' }, _('LAN IP')),
				E('td', { 'class': 'td left' }, lanIp)
			])
		]);
	}
});

'use strict';
'require view';
'require fs';
'require poll';
'require ui';

var CTL = '/usr/libexec/honk-ctl';

function ctl(action) {
	var args = [ action ];

	for (var i = 1; i < arguments.length; i++)
		args.push(String(arguments[i]));

	return fs.exec(CTL, args);
}

function readStatus() {
	return ctl('status').then(function(res) {
		if (res.code !== 0)
			throw new Error((res.stderr || '').trim() || _('Unable to read the service status'));

		return JSON.parse(res.stdout);
	});
}

function readLog() {
	return ctl('log', 150).then(function(res) {
		return (res.stdout || '').trim();
	});
}

return view.extend({
	load: function() {
		return Promise.all([
			readStatus().catch(function(e) { return { error: e.message }; }),
			readLog().catch(function() { return ''; })
		]);
	},

	render: function(data) {
		var self = this;

		this.nodes = {
			state: E('span', { 'class': 'label' }),
			version: E('td'),
			kernel: E('td'),
			btf: E('td'),
			config: E('td'),
			notice: E('div', { 'class': 'cbi-map-descr' }),
			log: E('pre', {
				'style': 'max-height:26em; margin:0; padding:8px; overflow:auto; ' +
					'white-space:pre-wrap; word-break:break-all; font-size:90%;'
			})
		};

		var row = function(title, node) {
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td left', 'width': '30%' }, [ title ]),
				E('td', { 'class': 'td left' }, [ node ])
			]);
		};

		var button = function(action, label, css) {
			return E('button', {
				'class': 'btn cbi-button ' + css,
				'click': function() { self.run(action); }
			}, [ label ]);
		};

		this.applyStatus(data[0]);
		this.nodes.log.textContent = data[1] || _('(no log lines yet)');

		poll.add(function() { return self.refresh(); }, 5);

		return E([
			E('h2', {}, [ _('honk') ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('Transparent proxy engine on eBPF. The routing configuration lives in ' +
					'/etc/honk/config.dae and is edited on the Configuration tab.')
			]),
			this.nodes.notice,
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, [ _('Service') ]),
				E('table', { 'class': 'table' }, [
					row(_('State'), this.nodes.state),
					row(_('Version'), this.nodes.version),
					row(_('Kernel'), this.nodes.kernel),
					row(_('Raw BTF'), this.nodes.btf),
					row(_('Configuration'), this.nodes.config)
				]),
				E('div', { 'class': 'cbi-page-actions' }, [
					button('start', _('Start'), 'cbi-button-apply'),
					button('stop', _('Stop'), 'cbi-button-reset'),
					button('restart', _('Restart'), 'cbi-button-action'),
					button('reload', _('Reload configuration'), 'cbi-button-action')
				])
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, [ _('Log') ]),
				E('div', { 'class': 'cbi-map-descr' }, [
					_('Last 150 lines from logread, or from the log file when the configuration names one.')
				]),
				this.nodes.log
			])
		]);
	},

	applyStatus: function(status) {
		var nodes = this.nodes;

		if (!status || status.error) {
			nodes.state.className = 'label danger';
			nodes.state.textContent = _('Unknown');
			nodes.version.textContent = '—';
			nodes.kernel.textContent = '—';
			nodes.btf.textContent = '—';
			nodes.config.textContent = '—';
			nodes.notice.textContent = status ? status.error : '';
			return;
		}

		nodes.state.className = 'label ' + (status.running ? 'success' : 'warning');
		nodes.state.textContent = status.running
			? _('Running (pid %s)').format(status.pid)
			: _('Stopped');
		nodes.version.textContent = status.version || '—';
		nodes.kernel.textContent = status.kernel || '—';
		nodes.btf.textContent = status.btf ? _('present') : _('missing');
		nodes.config.textContent = status.config || '—';

		nodes.notice.textContent = status.btf
			? ''
			: _('Raw BTF is missing: install the vmlinux-btf package, or honk cannot start.');
	},

	run: function(action) {
		var self = this;

		ctl(action).then(function(res) {
			if (res.code !== 0)
				throw new Error((res.stderr || res.stdout || '').trim() || _('The action failed'));
		}).then(function() {
			return self.refresh();
		}).catch(function(e) {
			ui.addTimeLimitedNotification(null, E('p', {}, [ e.message ]), 8000, 'danger');
		});
	},

	refresh: function() {
		var self = this;

		return Promise.all([
			readStatus().catch(function(e) { return { error: e.message }; }),
			readLog().catch(function() { return ''; })
		]).then(function(data) {
			self.applyStatus(data[0]);
			self.nodes.log.textContent = data[1] || _('(no log lines yet)');
		});
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});

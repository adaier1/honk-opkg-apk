'use strict';
'require view';
'require fs';
'require ui';

var CONF = '/etc/honk/config.dae';
var CTL = '/usr/libexec/honk-ctl';

return view.extend({
	load: function() {
		return fs.read(CONF).catch(function() { return ''; });
	},

	render: function(content) {
		var self = this;

		this.area = E('textarea', {
			'class': 'cbi-input-textarea',
			'spellcheck': 'false',
			'wrap': 'off',
			'style': 'width:100%; min-height:55vh; font-family:monospace; font-size:90%;'
		});
		this.area.value = content || '';

		var save = function(reload) {
			return fs.write(CONF, self.area.value).then(function() {
				return reload ? fs.exec(CTL, [ 'reload' ]) : null;
			}).then(function(res) {
				if (res && res.code !== 0)
					throw new Error((res.stderr || '').trim() || _('The reload was not delivered'));

				ui.addTimeLimitedNotification(null, E('p', {}, [ reload
					? _('Saved and reload signalled. Read the log to see whether the engine applied or rejected the file.')
					: _('Saved.') ]), 6000, 'info');
			}).catch(function(e) {
				ui.addTimeLimitedNotification(null, E('p', {}, [ e.message ]), 8000, 'danger');
			});
		};

		return E([
			E('h2', {}, [ _('honk configuration') ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('Editing %s. Save and reload only signals the running engine; it logs whether the candidate configuration was applied or rejected.').format(CONF)
			]),
			E('div', { 'class': 'cbi-section' }, [ this.area ]),
			E('div', { 'class': 'cbi-page-actions' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-save',
					'click': function() { save(false); }
				}, [ _('Save') ]),
				E('button', {
					'class': 'btn cbi-button cbi-button-apply',
					'click': function() { save(true); }
				}, [ _('Save and reload') ])
			])
		]);
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});

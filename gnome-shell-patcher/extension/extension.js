import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as SystemActions from 'resource:///org/gnome/shell/misc/systemActions.js';
import Gio from 'gi://Gio';

export default class CustomSuspendExtension extends Extension {
    enable() {
        this._systemActions = SystemActions.getDefault();

        this._originalActivateSuspend = this._systemActions.activateSuspend.bind(this._systemActions);
        this._systemActions.activateSuspend = () => {
            try {
                Gio.Subprocess.new(
                    ['/usr/local/bin/gnome-pause'],
                    Gio.SubprocessFlags.NONE
                );
            } catch (e) {
                logError(e, 'gnome-pause konnte nicht gestartet werden');
            }
        };

        // Suspend-Button auch auf dem Sperrbildschirm anzeigen.
        // GNOME versteckt ihn wenn CanSuspend='challenge' (Polkit will Auth),
        // aber unser Daemon braucht keine Polkit-Auth.
        this._originalUpdateSuspend = this._systemActions._updateSuspend.bind(this._systemActions);
        this._systemActions._updateSuspend = () => {
            this._originalUpdateSuspend();
            if (this._systemActions._canHaveSuspend) {
                const action = this._systemActions._actions.get('suspend');
                if (action)
                    action.available = true;
                this._systemActions.notify('can-suspend');
            }
        };
        this._systemActions._updateSuspend();
    }

    disable() {
        if (this._originalUpdateSuspend) {
            this._systemActions._updateSuspend = this._originalUpdateSuspend;
            this._originalUpdateSuspend = null;
            this._systemActions._updateSuspend();
        }
        if (this._originalActivateSuspend) {
            this._systemActions.activateSuspend = this._originalActivateSuspend;
            this._originalActivateSuspend = null;
        }
        this._systemActions = null;
    }
}

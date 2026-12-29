# ATH ELITE iOS — updated sources

1. Maintenance lock + Bool decode
2. Games section hide from website
3. Remote game feature toggles only
4. Hide/remove from website → UI list drop + active flags clear
5. UI never shows `.5013` extension text
6. Local LIVE CONFIGURATIONS / stage system removed from game decks
   - Free Fire / Free Fire Max screens only show website-published features
   - No local Packages / staged file list in the deck UI
   - ON/OFF talks only to website packages (download + apply / restore)
   - Orphan local cache under ATHMaintenance still pruned on sync

Rebuild/sign on macOS after setting ATHMaintenanceAPIBaseURL if needed.

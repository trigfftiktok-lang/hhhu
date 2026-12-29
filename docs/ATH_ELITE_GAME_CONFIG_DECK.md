# ATH ELITE Game Configuration Deck

The Feature tab now presents separate Free Fire and Free Fire Max profile cards. Each opens its own configuration deck and supports selecting `.5013` files, importing local `.5013` files, applying a selected package into ATH ELITE's private Application Support workspace, and restoring the previous workspace copy.

## Live website package delivery

The existing device sync API is reused. To stage a live package from the website, enqueue a `patch_package` device command with:

- `file_id`: identifier accepted by `GET /api/device/file/{file_id}`
- `name`: a safe filename ending in `.5013`
- `game`: `Free Fire` or `Free Fire Max` (optional; omitted packages remain in the general package list)

The app polls the existing `/api/device/sync` endpoint, downloads the package through the existing authenticated device-file endpoint, and lists staged `.5013` files in the matching game deck after refresh. The UI's Refresh action also requests an immediate sync.

## Safety boundary

Apply and Restore only copy files between ATH ELITE's own Application Support directories. The app does not write to, inject into, or modify Free Fire / Free Fire Max app containers, game memory, gameplay behavior, or protected system paths. The visible switches select a package in ATH ELITE; they are not gameplay-modification toggles.

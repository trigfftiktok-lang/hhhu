# Free Fire / Free Fire Max live package sync

## Packages

| File | Game | Bundle ID | Target |
| --- | --- | --- | --- |
| `packages/BODYFF.5013` | Free Fire | `com.dts.freefireth` | `Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer…` |
| `packages/BODYFFM.5013` | Free Fire Max | `com.dts.freefiremax` | same path under Max container |

Both are schema v4 `5013PATCH`, password-free (public content key).

## What the iOS client does now

1. Device registers + polls `/api/device/sync` every 10s while the app is active.
2. `patch_package` downloads the file into `Application Support/ATHMaintenance/{FreeFire|FreeFireMax}/`.
3. Feature → Free Fire / Free Fire Max deck lists staged + local `.5013` files.
4. **Apply** decrypts the package and calls `DevicePatchService.apply` so the replacement is written into the **game container** (requires kernel / bad_query / worse_query).
5. **Restore** uses the last `PatchTransaction` receipt for that project ID and rolls the file back.
6. Optional server flags:
   - `"auto_apply": true` on `patch_package` → stage + apply immediately
   - `"auto_restore": true` on `restore_package` → restore from latest receipt (optional `project_id`)

## Admin: upload packages to the Worker

1. Open the control dashboard (Worker URL).
2. Upload `BODYFF.5013` / `BODYFFM.5013` as kind `5013`.
3. Note each returned `file_id`.

## Admin: push live to a device

```http
POST /api/commands
Authorization: Bearer <ADMIN_TOKEN>
Content-Type: application/json

{
  "device_id": "<optional; omit to broadcast>",
  "type": "patch_package",
  "payload": {
    "file_id": "<id from upload>",
    "name": "BODYFF.5013",
    "game": "Free Fire",
    "auto_apply": true
  }
}
```

Free Fire Max:

```json
{
  "type": "patch_package",
  "payload": {
    "file_id": "<id>",
    "name": "BODYFFM.5013",
    "game": "Free Fire Max",
    "auto_apply": true
  }
}
```

Restore:

```json
{
  "type": "restore_package",
  "payload": {
    "file_id": "<id>",
    "name": "BODYFF.5013",
    "game": "Free Fire",
    "auto_restore": true,
    "project_id": "5AB93A2F-597E-4F71-AED1-0C6F482FEF8D"
  }
}
```

Project IDs:

- BODYFF → `5AB93A2F-597E-4F71-AED1-0C6F482FEF8D`
- BODYFFM → `11344140-D5AA-4864-A5DD-35A7D53B1573`

## Maintenance

`POST /api/maintenance` with `{ "enabled": true, "message": "…" }` is already polled by the client. Feature buttons `free_fire` / `free_fire_max` ship in the D1 seed.

## IPA wiring

Set in `Info.plist`:

```xml
<key>ATHMaintenanceAPIBaseURL</key>
<string>https://ath-elite-control.rasedog.workers.dev</string>
```

Rebuild/sign on macOS. Live sync only runs while the app is foregrounded (10s poll).

## Safety notes

- Apply/restore need a direct file-access backend. AirLift-only / unsupported devices stage packages but cannot write into Free Fire containers.
- Deck Apply validates that package `bundleIdentifiers` match the open game card.
- Original files are snapshotted by `PatchTransaction` before replace; Restore uses that receipt, not the `.5013` itself.


## Minimum OS

Deployment target is **iOS 15.0**. On iOS 15 the access backend is MHA (`legacyContainer`); Apply/Restore still use DevicePatchService when `SandboxAccess.hasDirectFileAccessBackend` is true.

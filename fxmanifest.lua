fx_version 'cerulean'
game 'gta5'
name 'dadi-wardlock'
author 'Dadi Market'
description 'Keeps players from losing their clothes when clothing numbers change'
version '1.0.0' -- x-release-please-version: release-please changes it
provide 'dadi-wardlock' -- so `ensure`, dependencies and `@dadi-wardlock/` paths work with a renamed folder
shared_scripts { 'config.lua', 'shared/*.lua' }
client_scripts { 'client/*.lua' }
-- In this order: main.lua uses the others, and a pattern does not promise an order.
-- A file that keeps a module in a local when it loads goes after that module.
server_scripts {
  '@oxmysql/lib/MySQL.lua', 'server/database.lua',
  'server/automatic.lua',
  'server/backup.lua', 'server/clothing_list.lua', 'server/packs.lua', 'server/commands.lua',
  'server/config_report.lua',
  'server/converter.lua',
  'server/correction.lua', 'server/fingerprint.lua', 'server/garment_files.lua', 'server/illenium.lua',
  'server/list_requests.lua',
  'server/qb_clothing.lua', 'server/registry.lua', 'server/saves.lua', 'server/scanner.lua',
  'server/skinchanger.lua',
  'server/undo.lua',
  'server/main.lua',
}
-- illenium-appearance loads it on the client: see docs/presets.md.
file 'illenium/outfits.lua'
dependency 'oxmysql'

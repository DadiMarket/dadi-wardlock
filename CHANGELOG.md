# Changelog

## [1.1.0](https://github.com/DadiMarket/dadi-wardlock/compare/v1.0.0...v1.1.0) (2027-01-02)


### Features

* block the saves of qb-clothing until the clothes are corrected ([#49](https://github.com/DadiMarket/dadi-wardlock/issues/49)) ([5485e18](https://github.com/DadiMarket/dadi-wardlock/commit/5485e18569b65286afd08a989de9fdd480d0bb15))
* delete the backup copies of an old correction ([#43](https://github.com/DadiMarket/dadi-wardlock/issues/43)) ([aafd894](https://github.com/DadiMarket/dadi-wardlock/commit/aafd89439dc14fced1f9fbaa19ef7639c633d0cf))
* migrate the clothes saved by qb-clothing ([#47](https://github.com/DadiMarket/dadi-wardlock/issues/47)) ([f392881](https://github.com/DadiMarket/dadi-wardlock/commit/f392881182981b2253e0133ba9896dd18611ef07))
* read and write the clothes of esx_skin and skinchanger ([#52](https://github.com/DadiMarket/dadi-wardlock/issues/52)) ([e4185b3](https://github.com/DadiMarket/dadi-wardlock/commit/e4185b389b006c3bb8ce3354bcd939830c198dc9))


### Bug Fixes

* correct the skins that have accents ([#37](https://github.com/DadiMarket/dadi-wardlock/issues/37)) ([c2832f7](https://github.com/DadiMarket/dadi-wardlock/commit/c2832f791845eff333edf1d8337561976258bb7a))
* forget the old garments of a record that a player saves again ([#40](https://github.com/DadiMarket/dadi-wardlock/issues/40)) ([b4d7db6](https://github.com/DadiMarket/dadi-wardlock/commit/b4d7db6b030d5ecdd9d50d6e75ceed1ac02eaa8a))
* keep a garment saved later with the number that it had before ([#45](https://github.com/DadiMarket/dadi-wardlock/issues/45)) ([7ee9c56](https://github.com/DadiMarket/dadi-wardlock/commit/7ee9c569bfa33490e46d71122a02ea6137fc0aac))
* keep what a player saved later when a correction is undone ([#39](https://github.com/DadiMarket/dadi-wardlock/issues/39)) ([230b0c9](https://github.com/DadiMarket/dadi-wardlock/commit/230b0c96f44cb38be7f56e4af4b85a17cbd154a6))
* load packs.lua before commands.lua ([#38](https://github.com/DadiMarket/dadi-wardlock/issues/38)) ([0268aea](https://github.com/DadiMarket/dadi-wardlock/commit/0268aea18135cd3f263c7ab608e87d546ec9efb4))

## [1.0.0](https://github.com/DadiMarket/dadi-wardlock/compare/v0.1.0...v1.0.0) (2026-12-29)


### Features

* add the administrator commands ([12e8b4d](https://github.com/DadiMarket/dadi-wardlock/commit/12e8b4d2138375945baf5efb51f0f7243a44ab13))
* add the resource skeleton and its configuration ([b58d204](https://github.com/DadiMarket/dadi-wardlock/commit/b58d20476a370f23dec0e7539343e41e665697b5))
* back up records before changing them ([c46417a](https://github.com/DadiMarket/dadi-wardlock/commit/c46417a3e130e16c313feb08796a6af889263e04))
* block saves on illenium-appearance 5.x until clothes are corrected ([842dca9](https://github.com/DadiMarket/dadi-wardlock/commit/842dca9f003c015685fe323f18dcfb802f7a88b3))
* convert a saved number to its current one ([7474dd4](https://github.com/DadiMarket/dadi-wardlock/commit/7474dd4b0f5e1e9da4bc20e54b8e0c3f28f85726))
* convert the presets of other resources ([434c735](https://github.com/DadiMarket/dadi-wardlock/commit/434c7356710304056c4356c074a780005c9907c2))
* correct the job outfits of illenium-appearance in memory ([82f124f](https://github.com/DadiMarket/dadi-wardlock/commit/82f124f179503bdf065974f772a31501549aed0b))
* correct the saved clothes when the clothing changes ([7199f4d](https://github.com/DadiMarket/dadi-wardlock/commit/7199f4de8de7d7ff8106e4c7769fcc6227117e09))
* give each garment a permanent ID ([0308653](https://github.com/DadiMarket/dadi-wardlock/commit/03086534e0fbe3f5788a398d8b5f6c691e3dc01d))
* keep working with a renamed resource folder ([1e27c3d](https://github.com/DadiMarket/dadi-wardlock/commit/1e27c3d98442c84c100f1d7d86776f2bc527ca21))
* migrate the saved clothes with a dry run and a report ([b46ea3c](https://github.com/DadiMarket/dadi-wardlock/commit/b46ea3c20e2ae6323f9591e3661b91c570d63c62))
* pause a pack that changed inside ([41edb2b](https://github.com/DadiMarket/dadi-wardlock/commit/41edb2bfba0d7a76e75bb8a9f5f9308a39768de0))
* read and write the clothes of illenium-appearance ([b003799](https://github.com/DadiMarket/dadi-wardlock/commit/b0037999060d6d5102976f0b54ade5204d0355d2))
* read and write the clothes of qb-clothing ([ab0498a](https://github.com/DadiMarket/dadi-wardlock/commit/ab0498a2729af850c88c8c9c2ab9dd2e16675ad0))
* read the clothing list from the game ([b755d46](https://github.com/DadiMarket/dadi-wardlock/commit/b755d4620702e2310936262d6050f0506c3561c9))
* report the clothing numbers of the configuration that changed ([2e7d3d6](https://github.com/DadiMarket/dadi-wardlock/commit/2e7d3d6a9fd34fbf41ff0935b73d70f853e006fc))
* scan the files of the clothing packs ([ffc46df](https://github.com/DadiMarket/dadi-wardlock/commit/ffc46df650d644021fd2017a36baa623ff38ede7))


### Bug Fixes

* ask for qbx-lint only when it is needed ([65fa2ae](https://github.com/DadiMarket/dadi-wardlock/commit/65fa2ae1a6c43d8d1a8e7e1ab830cc1e2a624ae1))
* let the server work while the scanner tries files as folders ([b297fd7](https://github.com/DadiMarket/dadi-wardlock/commit/b297fd7871949dfb26700a858f4a88eae5c6ce7a))
* report a configuration file without its table ([02690b1](https://github.com/DadiMarket/dadi-wardlock/commit/02690b174a9fd4599093f0ce513642b47218f8d4))
* say that another clothing list is being saved ([3fbaa08](https://github.com/DadiMarket/dadi-wardlock/commit/3fbaa0843c77e55d1066749aa138df6108def08a))
* spread the registration of the clothing list over several frames ([13575eb](https://github.com/DadiMarket/dadi-wardlock/commit/13575eb82e2181970a0e623d9309e388a1c32a47))

# Changelog

## [0.12.0](https://github.com/bottrall/skyward/compare/v0.11.0...v0.12.0) (2027-01-02)


### ⚠ BREAKING CHANGES

* **orm:** Every query and write needs `.run`. Replace `to_a` and Enumerable methods on a query with `run`, `into` on a read with `select`, and `into` before a write with `returning` after it. Replace `insert!`, `insert_all!`, `update!` and `delete!` with `insert`, `insert_all`, `update` and `delete` followed by `run!`. Move `on_conflict_do_nothing` and `on_conflict_do_update` after the insert. Regenerate signatures with `skyward signatures`.

### Features

* **orm:** add typed expressions for columns and conditions ([#389](https://github.com/bottrall/skyward/issues/389)) ([2bbfa32](https://github.com/bottrall/skyward/commit/2bbfa326897c9a6586f22c70e79032208a215943))
* **orm:** group by expressions, with having and aggregates ([#392](https://github.com/bottrall/skyward/issues/392)) ([43d20e5](https://github.com/bottrall/skyward/commit/43d20e564337f7b5db516d0f63d118e2643edf11))
* **orm:** join on any condition and add cross joins ([#390](https://github.com/bottrall/skyward/issues/390)) ([82ac20a](https://github.com/bottrall/skyward/commit/82ac20aad2582ef718e3913996453060e2cd4b83))
* **orm:** run queries with run, and replace into with select ([#387](https://github.com/bottrall/skyward/issues/387)) ([5a3b1a8](https://github.com/bottrall/skyward/commit/5a3b1a84ca00580128810246fdf7fc835f7ca607))
* **orm:** update many rows with their own values in one statement ([#395](https://github.com/bottrall/skyward/issues/395)) ([d3eb5a7](https://github.com/bottrall/skyward/commit/d3eb5a7c0f70f59ccbf4a777c4f2a347c538849b))
* **orm:** use a query as a table, with `with` and `distinct` ([#396](https://github.com/bottrall/skyward/issues/396)) ([28da363](https://github.com/bottrall/skyward/commit/28da3633d61f918a3aa8d221bfae3ce33bc7b297))
* **orm:** use a query as a value inside another query ([#393](https://github.com/bottrall/skyward/issues/393)) ([4d67f0c](https://github.com/bottrall/skyward/commit/4d67f0c54dbd8edb04e7507cb6b97137ac012503))


### Performance Improvements

* **orm:** read date columns faster ([#386](https://github.com/bottrall/skyward/issues/386)) ([3837982](https://github.com/bottrall/skyward/commit/38379820d2c00c6e8c6223502fa393e6b3e2c1c2))

## [0.11.0](https://github.com/bottrall/skyward/compare/v0.10.0...v0.11.0) (2026-12-30)


### ⚠ BREAKING CHANGES

* **orm:** the next migration each app generates drops its enum columns' checks. To keep one, declare it with `check`. Reading a value an enum doesn't list, in a column or a list, now raises TypeError.

### Features

* let enum take Integers ([#375](https://github.com/bottrall/skyward/issues/375)) ([8d623e4](https://github.com/bottrall/skyward/commit/8d623e4c0cedb5aae954c2b4405ca0fa94caa72b))
* make a field's description optional ([#373](https://github.com/bottrall/skyward/issues/373)) ([29f54be](https://github.com/bottrall/skyward/commit/29f54be1b0dad80202aa0770dea1ba3999a3b2d9))
* **orm:** stop writing a check constraint for an enum column ([#378](https://github.com/bottrall/skyward/issues/378)) ([42b63fc](https://github.com/bottrall/skyward/commit/42b63fc5f802c974c0ef61216bbfedc4a549df01))


### Bug Fixes

* **core:** declare .members in Skyward.data signatures ([#374](https://github.com/bottrall/skyward/issues/374)) ([01e24ef](https://github.com/bottrall/skyward/commit/01e24ef8fc92727008de55d43f97f12a0c86ab4c))

## [0.10.0](https://github.com/bottrall/skyward/compare/v0.9.1...v0.10.0) (2026-12-30)


### ⚠ BREAKING CHANGES

* tables and endpoints are no longer read from rbs-inline comments. Declare each column with `field :name, type, description: '...'` in place of its `attr_reader` and its `default`. Replace request and response `Data` classes with `Skyward.data do ... end`. Write each route directly above its method, without `to:`, and give it `returns:` and, where it has them, `query:`, `body:` and `or:`. Path parameters are Strings, so convert them in the method (`id.to_i`). Remove `strict:` from `Skyward.app`, `SKYWARD_STRICT` and `signatures:` from `Skyward.connect`. Give each provider a return type. Then run `skyward signatures` and commit `sig/generated/skyward.rbs`.

### Features

* define tables and endpoints with a typed DSL ([#344](https://github.com/bottrall/skyward/issues/344)) ([ac2c82a](https://github.com/bottrall/skyward/commit/ac2c82a37615e0ee314ac7dbdb68bc30f7b5728a))

## [0.9.1](https://github.com/bottrall/skyward/compare/v0.9.0...v0.9.1) (2026-12-29)


### Bug Fixes

* **api:** allow overlapping union members in OpenAPI ([#359](https://github.com/bottrall/skyward/issues/359)) ([f9c505d](https://github.com/bottrall/skyward/commit/f9c505d394d5797ffa1dfbac5b906466299334a9))
* **orm:** drop reloaded table classes from the schema check ([#366](https://github.com/bottrall/skyward/issues/366)) ([62a74c5](https://github.com/bottrall/skyward/commit/62a74c5211abee5426ee9cf85df1a4b49bc025dd)), refs [#348](https://github.com/bottrall/skyward/issues/348)
* **orm:** pass skyward check when an app's bundle loads pg ([#363](https://github.com/bottrall/skyward/issues/363)) ([c93589f](https://github.com/bottrall/skyward/commit/c93589fa420aa1a1e9919c8c2f79ae1dd7cc39b0))
* **orm:** quote table and column names in migrations ([#364](https://github.com/bottrall/skyward/issues/364)) ([a20db52](https://github.com/bottrall/skyward/commit/a20db52c630bc53b111d252ae5f182dc1cb5d051)), refs [#345](https://github.com/bottrall/skyward/issues/345)
* **orm:** reload table classes loaded without Zeitwerk ([#368](https://github.com/bottrall/skyward/issues/368)) ([ac1cae3](https://github.com/bottrall/skyward/commit/ac1cae3b92c9752c7d3993af306fba3385cd2f45)), refs [#365](https://github.com/bottrall/skyward/issues/365)
* **orm:** scaffold PostgreSQL array columns as Arrays ([#362](https://github.com/bottrall/skyward/issues/362)) ([3030968](https://github.com/bottrall/skyward/commit/30309687b0467dbee437cedfe6faf5e2f004a19a))

## [0.9.0](https://github.com/bottrall/skyward/compare/v0.8.0...v0.9.0) (2026-12-29)


### ⚠ BREAKING CHANGES

* **orm:** connecting to a SQLite file switches it to WAL mode. Back it up with VACUUM INTO rather than by copying the file, which can miss recent writes, and keep it on a local disk. Skyward.transaction on SQLite takes the write lock from its start, even if it only reads.

### Bug Fixes

* **orm:** let concurrent SQLite transactions wait, not fail ([#358](https://github.com/bottrall/skyward/issues/358)) ([a4a391f](https://github.com/bottrall/skyward/commit/a4a391f1bb15fbe7e9e416b2d2261c3a8e76105e))


### Documentation

* keep the READMEs and guides to what an app needs ([#342](https://github.com/bottrall/skyward/issues/342)) ([0a567c9](https://github.com/bottrall/skyward/commit/0a567c9e383783d689abd8d91caca62542a83949))

## [0.8.0](https://github.com/bottrall/skyward/compare/v0.7.0...v0.8.0) (2026-12-27)


### Features

* **api:** stream responses and server-sent events ([#338](https://github.com/bottrall/skyward/issues/338)) ([f3333ad](https://github.com/bottrall/skyward/commit/f3333adadd0c27bb04b5b30c1f8da07c2dbda610))

## [0.7.0](https://github.com/bottrall/skyward/compare/v0.6.0...v0.7.0) (2026-12-27)


### ⚠ BREAKING CHANGES

* **api:** `mount` no longer takes `requires:`. Declare a `before` hook in the API class that asks for the provider instead: `before :require_user`, with a method that takes `current_user:` and returns nil.

### Features

* **api:** let use take a typed middleware class or a block ([#330](https://github.com/bottrall/skyward/issues/330)) ([aa6230a](https://github.com/bottrall/skyward/commit/aa6230ab502b974548faf9df55af2ca1d0b79d56))
* **api:** replace mount's requires: with before hooks ([#333](https://github.com/bottrall/skyward/issues/333)) ([95a3eee](https://github.com/bottrall/skyward/commit/95a3eeeae5238104bc66bff88004159c3f322583))
* **orm:** accept a union of strings as a column type ([#332](https://github.com/bottrall/skyward/issues/332)) ([4fd9b75](https://github.com/bottrall/skyward/commit/4fd9b75d3752516768f75e08175b5244feec06f1)), refs [#324](https://github.com/bottrall/skyward/issues/324)
* **orm:** support upserts with on_conflict ([#336](https://github.com/bottrall/skyward/issues/336)) ([d9c2546](https://github.com/bottrall/skyward/commit/d9c25460f99c448b3f882318d2e89f18b9258ceb)), refs [#326](https://github.com/bottrall/skyward/issues/326)


### Bug Fixes

* **orm:** let apps type-check without Minitest in their Gemfile ([#331](https://github.com/bottrall/skyward/issues/331)) ([01b1bef](https://github.com/bottrall/skyward/commit/01b1bef94182f00c22765b96bae107fa708bd6fe))
* **orm:** notice a check whose rule changed ([#335](https://github.com/bottrall/skyward/issues/335)) ([55db10f](https://github.com/bottrall/skyward/commit/55db10f8abf4dac047d80a33a17d2d3d87a47ad7)), refs [#319](https://github.com/bottrall/skyward/issues/319)


### Performance Improvements

* **api:** build a misfit's path only when a value misfits ([#334](https://github.com/bottrall/skyward/issues/334)) ([30ba901](https://github.com/bottrall/skyward/commit/30ba9013568b6bbe387c6ed4d5ce0e83c5569ca3)), refs [#325](https://github.com/bottrall/skyward/issues/325)

## [0.6.0](https://github.com/bottrall/skyward/compare/v0.5.0...v0.6.0) (2026-12-26)


### ⚠ BREAKING CHANGES

* **orm:** a BigDecimal column on SQLite must be declared TEXT COLLATE decimal, and Skyward.connect refuses a plain TEXT one. Run skyward migration, then skyward migrate, which rebuilds each table and keeps its rows. A check that compares the column now compares numbers, so fix any row that only passed it as text first, or the rebuild fails. A BigDecimal of more than 1,000 digits raises an ArgumentError on SQLite.

### Features

* **orm:** add bytes columns ([#318](https://github.com/bottrall/skyward/issues/318)) ([eaea008](https://github.com/bottrall/skyward/commit/eaea008c2840212a70423d017d11f8c5c0ca0dfe))
* **orm:** compare and sum exact decimals on SQLite ([#316](https://github.com/bottrall/skyward/issues/316)) ([d3f030a](https://github.com/bottrall/skyward/commit/d3f030a95d9abd472f8b30745fe57f28b9b4a84a))

## [0.5.0](https://github.com/bottrall/skyward/compare/v0.4.3...v0.5.0) (2026-12-25)


### Features

* **api:** add a cookie helper with safe defaults ([#307](https://github.com/bottrall/skyward/issues/307)) ([808b2e7](https://github.com/bottrall/skyward/commit/808b2e72f7778e4835e5f2371afe718ddcca3184))
* **api:** add cache_control: to static ([4a16877](https://github.com/bottrall/skyward/commit/4a16877130371f25bdc9d3a00dd9b4f5ced4d38e))
* **api:** add fallback: to static, for a single-page app's routes ([c73b5ec](https://github.com/bottrall/skyward/commit/c73b5ec83b724f15bd65143e4f03650e7a98cbb8))
* **api:** let cookie set every attribute, and send several ([#315](https://github.com/bottrall/skyward/issues/315)) ([824664a](https://github.com/bottrall/skyward/commit/824664a4eb90cda4d418c411e4375279295c1eff))
* **api:** require a provider for a whole mount ([#308](https://github.com/bottrall/skyward/issues/308)) ([0719022](https://github.com/bottrall/skyward/commit/071902279e33a8ed2625c7fed66b691c345489ba))
* **api:** run skyward openapi without a database ([#311](https://github.com/bottrall/skyward/issues/311)) ([1857cca](https://github.com/bottrall/skyward/commit/1857cca545d72f3cfa115b84c2261dd031f39225))
* **api:** run skyward routes and check without a database ([#313](https://github.com/bottrall/skyward/issues/313)) ([c5a6c6e](https://github.com/bottrall/skyward/commit/c5a6c6e697ca4a4039fe4e7e8a40a9f0d3c6257c))


### Performance Improvements

* **core:** check unchanged signatures with less memory ([#302](https://github.com/bottrall/skyward/issues/302)) ([5d7333a](https://github.com/bottrall/skyward/commit/5d7333a88fda3f3fc9ca675049dff6be5194271f))


### Documentation

* remove the homepage's "All guides" link ([#301](https://github.com/bottrall/skyward/issues/301)) ([031bba3](https://github.com/bottrall/skyward/commit/031bba380974adeef1156a31338140983d9bae89))

## [0.4.3](https://github.com/bottrall/skyward/compare/v0.4.2...v0.4.3) (2026-12-20)


### Bug Fixes

* **skyward:** keep the shell's BUNDLE_ variables when skyward new runs outside a bundle ([#290](https://github.com/bottrall/skyward/issues/290)) ([8f1e8bc](https://github.com/bottrall/skyward/commit/8f1e8bcc631ecd0c729f78d3b6d1d76a0cca2a6f))

## [0.4.2](https://github.com/bottrall/skyward/compare/v0.4.1...v0.4.2) (2026-11-28)


### Documentation

* build the docs site with bearings ([#248](https://github.com/bottrall/skyward/issues/248)) ([f926d89](https://github.com/bottrall/skyward/commit/f926d896aa488d010c3f44ad336ea95f24335cf0))

## [0.4.1](https://github.com/bottrall/skyward/compare/v0.4.0...v0.4.1) (2026-11-15)


### Bug Fixes

* **orm:** write single-quoted strings in scaffolded classes ([#228](https://github.com/bottrall/skyward/issues/228)) ([ab0999f](https://github.com/bottrall/skyward/commit/ab0999f443077aeba81076c6eaf69b8bfac6a935))


### Performance Improvements

* **api:** compile every route into one matcher at boot ([#223](https://github.com/bottrall/skyward/issues/223)) ([0834e46](https://github.com/bottrall/skyward/commit/0834e46b799788356d92f43b4faa7fefe803ab27)), closes [#185](https://github.com/bottrall/skyward/issues/185)
* **core:** load one RBS environment for the API and the ORM to share ([#238](https://github.com/bottrall/skyward/issues/238)) ([d90f983](https://github.com/bottrall/skyward/commit/d90f9836c0a43bceb3babafef8dc2c92235fab02)), closes [#217](https://github.com/bottrall/skyward/issues/217)
* **orm:** cache each query's SQL by shape ([#225](https://github.com/bottrall/skyward/issues/225)) ([e63a64b](https://github.com/bottrall/skyward/commit/e63a64bef3154d86ec6e4f1d24f920cb582aabd4)), closes [#187](https://github.com/bottrall/skyward/issues/187)
* **orm:** compile row decoders into Ruby, with no per-row hash ([#227](https://github.com/bottrall/skyward/issues/227)) ([7fb8281](https://github.com/bottrall/skyward/commit/7fb8281f29ef34105d40aa89cbe260235e9ddee1)), closes [#186](https://github.com/bottrall/skyward/issues/186)
* **orm:** reuse prepared statements on each connection ([#226](https://github.com/bottrall/skyward/issues/226)) ([8269a28](https://github.com/bottrall/skyward/commit/8269a28eaa362d62c3077ead836e2d4bd8bfea3c))

## [0.4.0](https://github.com/bottrall/skyward/compare/v0.3.0...v0.4.0) (2026-11-14)


### Features

* **api:** keep String keys at every level of a Hash[String, untyped] ([#194](https://github.com/bottrall/skyward/issues/194)) ([74274f8](https://github.com/bottrall/skyward/commit/74274f8bf9b94264a70523c881a2528b295b95cb)), closes [#166](https://github.com/bottrall/skyward/issues/166)
* **api:** read and write BigDecimal as a decimal string ([#204](https://github.com/bottrall/skyward/issues/204)) ([1e4f27c](https://github.com/bottrall/skyward/commit/1e4f27ceb0a92a40e95219e24fcb68e11ac3dc23))
* **api:** send Rack triples from untyped endpoints ([#193](https://github.com/bottrall/skyward/issues/193)) ([9da87ea](https://github.com/bottrall/skyward/commit/9da87ea75069de6e2b5de0ff7a8e44e821b79f0a)), closes [#178](https://github.com/bottrall/skyward/issues/178)
* **api:** show source excerpts and Did you mean hints in boot errors ([#208](https://github.com/bottrall/skyward/issues/208)) ([c85a0dc](https://github.com/bottrall/skyward/commit/c85a0dcd1a3a312e614b8c4020403f41d8015b31))
* **core:** keep the aliases a reader is given when reading types ([#190](https://github.com/bottrall/skyward/issues/190)) ([4b6d3eb](https://github.com/bottrall/skyward/commit/4b6d3ebed101ece282448a86a8ec38307c6e31f7)), closes [#157](https://github.com/bottrall/skyward/issues/157)
* **core:** point boot errors at the source ([#201](https://github.com/bottrall/skyward/issues/201)) ([582e8a0](https://github.com/bottrall/skyward/commit/582e8a01f39c5ad2491aa1f513a0a088985ef739))
* **core:** read BigDecimal as a decimal scalar ([#197](https://github.com/bottrall/skyward/issues/197)) ([b75483b](https://github.com/bottrall/skyward/commit/b75483b31c0fcedddd94e3f0a239e5529e15180a)), closes [#164](https://github.com/bottrall/skyward/issues/164)
* **orm:** add an instrument: hook to Skyward.connect ([#209](https://github.com/bottrall/skyward/issues/209)) ([4708eed](https://github.com/bottrall/skyward/commit/4708eed37e52e734f908002d1d3b3bb6356a15ce))
* **orm:** add Array[T] columns ([#215](https://github.com/bottrall/skyward/issues/215)) ([83f5088](https://github.com/bottrall/skyward/commit/83f508831ec3d1c6eb41459d5a9f1b319e40271f))
* **orm:** add BigDecimal columns ([#212](https://github.com/bottrall/skyward/issues/212)) ([22cc69b](https://github.com/bottrall/skyward/commit/22cc69b058e4c96b12cd955130920770c191e16e))
* **orm:** add Hash[String, untyped] columns ([#202](https://github.com/bottrall/skyward/issues/202)) ([c7ac175](https://github.com/bottrall/skyward/commit/c7ac175ff3a24533895ce803e11ea1062e7d0edb))
* **orm:** add insert_all and insert_all! ([#200](https://github.com/bottrall/skyward/issues/200)) ([6357dd8](https://github.com/bottrall/skyward/commit/6357dd857536210bbc44d03cafa1380833ee296a)), closes [#173](https://github.com/bottrall/skyward/issues/173)
* **orm:** add merge, to combine two queries ([#198](https://github.com/bottrall/skyward/issues/198)) ([8f5b790](https://github.com/bottrall/skyward/commit/8f5b790033df94ce3f28cebe6609fa5299f17077)), closes [#174](https://github.com/bottrall/skyward/issues/174)
* **orm:** add skyward scaffold, printing a table class for an existing table ([#210](https://github.com/bottrall/skyward/issues/210)) ([1a58c35](https://github.com/bottrall/skyward/commit/1a58c3517cb2ad9224517e886ccbd5084b7b88cc))
* **orm:** add Skyward.using to switch databases for a block ([#203](https://github.com/bottrall/skyward/issues/203)) ([ec6157c](https://github.com/bottrall/skyward/commit/ec6157cc570eff54a65324eb9eabcae79e028cb0))
* **orm:** add the uuid, int32 and int16 column types ([#196](https://github.com/bottrall/skyward/issues/196)) ([33b6edb](https://github.com/bottrall/skyward/commit/33b6edbedc933d8c93e0f9ad186e82ce99e97925)), closes [#158](https://github.com/bottrall/skyward/issues/158)
* **orm:** show source excerpts and Did you mean hints in boot errors ([#207](https://github.com/bottrall/skyward/issues/207)) ([4b620b0](https://github.com/bottrall/skyward/commit/4b620b0f8576f44d73445555bec147b0a91ec9e8))


### Bug Fixes

* **orm:** accept SQLite BOOLEAN, DATE and DATETIME columns ([#195](https://github.com/bottrall/skyward/issues/195)) ([ebc83d3](https://github.com/bottrall/skyward/commit/ebc83d34218a07dc43164ce5ca1f5b82a2330621)), closes [#182](https://github.com/bottrall/skyward/issues/182)
* **orm:** keep the indexes and constraints a table class can't declare ([#199](https://github.com/bottrall/skyward/issues/199)) ([9ad5d26](https://github.com/bottrall/skyward/commit/9ad5d268b644bf6f6b8aade3c6a887d2fc521448)), closes [#179](https://github.com/bottrall/skyward/issues/179)
* **orm:** read generated columns, and never write or drop one ([#205](https://github.com/bottrall/skyward/issues/205)) ([ba2e740](https://github.com/bottrall/skyward/commit/ba2e740b7ba678c5f05c6891782af406bd2759ce))
* **orm:** rename a matching constraint instead of dropping and re-adding it ([#206](https://github.com/bottrall/skyward/issues/206)) ([5b8ba20](https://github.com/bottrall/skyward/commit/5b8ba2060a7acfb4f347e109e04947decba0da1c))
* **orm:** scaffold jsonb and json columns as Hash[String, untyped] ([#214](https://github.com/bottrall/skyward/issues/214)) ([15490e8](https://github.com/bottrall/skyward/commit/15490e8e6a8d4692f4091502e857e2d1a6f00c3d))

## [0.3.0](https://github.com/bottrall/skyward/compare/v0.2.0...v0.3.0) (2026-11-11)


### Features

* **api:** regenerate sig/generated on save under skyward serve ([#163](https://github.com/bottrall/skyward/issues/163)) ([f8f79b4](https://github.com/bottrall/skyward/commit/f8f79b4d6686b139d6b6086c760ed62b8a7fb17c)), closes [#162](https://github.com/bottrall/skyward/issues/162)
* **core:** keep sig/generated current for every command that reads types ([#150](https://github.com/bottrall/skyward/issues/150)) ([2105424](https://github.com/bottrall/skyward/commit/21054242fdf8e8e90ea67204507320b6758a07a0)), closes [#145](https://github.com/bottrall/skyward/issues/145)
* **examples:** move the todos example onto the ORM ([#133](https://github.com/bottrall/skyward/issues/133)) ([d616e61](https://github.com/bottrall/skyward/commit/d616e615190061c82e1d3cd90b01db2633e71bb6)), closes [#66](https://github.com/bottrall/skyward/issues/66)
* **examples:** split the todos example into SQLite and PostgreSQL apps ([#138](https://github.com/bottrall/skyward/issues/138)) ([3ce3be1](https://github.com/bottrall/skyward/commit/3ce3be1bb01de3a19741c948a23c487716641184)), closes [#137](https://github.com/bottrall/skyward/issues/137)
* **orm:** add a delete that returns a violation ([#130](https://github.com/bottrall/skyward/issues/130)) ([2bf5d8a](https://github.com/bottrall/skyward/commit/2bf5d8a2a8a7c581a14b1592ac54719b11be1a4f)), closes [#58](https://github.com/bottrall/skyward/issues/58)
* **orm:** add empty migrations ([#116](https://github.com/bottrall/skyward/issues/116)) ([243b3fc](https://github.com/bottrall/skyward/commit/243b3fcb51294fbbbf1de100d20d5802dbda8167)), closes [#62](https://github.com/bottrall/skyward/issues/62)
* **orm:** add insert, insert!, update, update! and delete! with RETURNING ([#129](https://github.com/bottrall/skyward/issues/129)) ([9e40ca1](https://github.com/bottrall/skyward/commit/9e40ca1c197a7af3b9d6d72e0e3cc78da9151231)), closes [#57](https://github.com/bottrall/skyward/issues/57)
* **orm:** add into projections ([#125](https://github.com/bottrall/skyward/issues/125)) ([4c8e335](https://github.com/bottrall/skyward/commit/4c8e3354672cf42288bbeb317ca6da8fe52dfd21)), closes [#51](https://github.com/bottrall/skyward/issues/51)
* **orm:** add join and left_join ([#126](https://github.com/bottrall/skyward/issues/126)) ([824fe78](https://github.com/bottrall/skyward/commit/824fe7871e313e0a5cc75dbe47eabd61e8eb00ac))
* **orm:** add limit, offset and exists? ([#120](https://github.com/bottrall/skyward/issues/120)) ([026b885](https://github.com/bottrall/skyward/commit/026b885ebc7b07f8c0be2c8d970e6ac0c0fb6f5f))
* **orm:** add ranges, SQL strings, exclude and or ([#124](https://github.com/bottrall/skyward/issues/124)) ([797efd6](https://github.com/bottrall/skyward/commit/797efd6cd022c42ac2322d541e30f7e067497d42))
* **orm:** add skyward rollback and skyward status ([#127](https://github.com/bottrall/skyward/issues/127)) ([a0eb1dd](https://github.com/bottrall/skyward/commit/a0eb1dd41bb13900ebb0a8f495083c363d6bfb1a)), closes [#64](https://github.com/bottrall/skyward/issues/64)
* **orm:** add Skyward::ORM::Transactional ([#119](https://github.com/bottrall/skyward/issues/119)) ([9182f6f](https://github.com/bottrall/skyward/commit/9182f6fca0feaa1e9d788e2e40d6b92fbf384a4a)), closes [#59](https://github.com/bottrall/skyward/issues/59)
* **orm:** add Skyward.query for raw SQL ([#118](https://github.com/bottrall/skyward/issues/118)) ([c6d534b](https://github.com/bottrall/skyward/commit/c6d534b7b89501922387fca5231de184c328f142)), closes [#55](https://github.com/bottrall/skyward/issues/55)
* **orm:** add the adapter seam, with a SQLite adapter ([#112](https://github.com/bottrall/skyward/issues/112)) ([9e7f59f](https://github.com/bottrall/skyward/commit/9e7f59fb376a66e2c55ec53279381b658f2bf237)), closes [#46](https://github.com/bottrall/skyward/issues/46)
* **orm:** add the PostgreSQL adapter ([#128](https://github.com/bottrall/skyward/issues/128)) ([eb77ef1](https://github.com/bottrall/skyward/commit/eb77ef114a4d704e25f22d3e511c77233dbd9ea1))
* **orm:** check the schema at connect ([#114](https://github.com/bottrall/skyward/issues/114)) ([f2e8068](https://github.com/bottrall/skyward/commit/f2e80681df3a9f4f5833f1138cceff2713ecaff9))
* **orm:** check values against column types when a query is built ([#121](https://github.com/bottrall/skyward/issues/121)) ([53d5341](https://github.com/bottrall/skyward/commit/53d53414964cb8c0c7e9d4b0ba4c71db55f69d8e)), closes [#56](https://github.com/bottrall/skyward/issues/56)
* **orm:** declare tables, with rows as frozen values ([#110](https://github.com/bottrall/skyward/issues/110)) ([0368eee](https://github.com/bottrall/skyward/commit/0368eeedbeb6d6682dd645e3044bfb72ecd9c313)), closes [#45](https://github.com/bottrall/skyward/issues/45)
* **orm:** generate migrations for drops, changes, indexes and constraints ([#122](https://github.com/bottrall/skyward/issues/122)) ([7623dc8](https://github.com/bottrall/skyward/commit/7623dc8212305f85beb3a529218571f85174ae4f))
* **orm:** generate migrations for new tables and columns ([#113](https://github.com/bottrall/skyward/issues/113)) ([31f1f89](https://github.com/bottrall/skyward/commit/31f1f8922ee4934f2a18890571c6d8a90404fedc))
* **orm:** pool connections, with transactions held per fiber ([#115](https://github.com/bottrall/skyward/issues/115)) ([268cb70](https://github.com/bottrall/skyward/commit/268cb70161f54204c97a90cf9a06e47825a9ad16))
* **orm:** query with where, order, group, first, count and find_by ([#117](https://github.com/bottrall/skyward/issues/117)) ([3d322d2](https://github.com/bottrall/skyward/commit/3d322d2ddcdf466d4227d83bc88337240f4978b0))
* **orm:** return nothing from writes unless into asks for rows ([#151](https://github.com/bottrall/skyward/issues/151)) ([adb8a30](https://github.com/bottrall/skyward/commit/adb8a30c84987b5aadaa9f2ce64f09ac017b8ec8)), closes [#144](https://github.com/bottrall/skyward/issues/144)
* **orm:** run migrations with a lock and checksums ([#123](https://github.com/bottrall/skyward/issues/123)) ([85125aa](https://github.com/bottrall/skyward/commit/85125aa6d80ea426ae2771813634967b8713ceaf))
* **skyward:** add skyward new ([#134](https://github.com/bottrall/skyward/issues/134)) ([f07637f](https://github.com/bottrall/skyward/commit/f07637f5ebc4e09aec2be002972639bbb37b798a)), closes [#67](https://github.com/bottrall/skyward/issues/67)
* **skyward:** make skyward new write a blank app ([#152](https://github.com/bottrall/skyward/issues/152)) ([c041473](https://github.com/bottrall/skyward/commit/c041473269548d3fe0c41c3d66e159a10716dbf5)), closes [#147](https://github.com/bottrall/skyward/issues/147)


### Bug Fixes

* **api,orm:** refuse non-finite Floats where they can't round-trip ([#156](https://github.com/bottrall/skyward/issues/156)) ([0e7e865](https://github.com/bottrall/skyward/commit/0e7e86539ac62269aa0d2b22b59947abfd4def8b)), closes [#132](https://github.com/bottrall/skyward/issues/132)
* **orm:** accept uuid, citext and real columns when checking the schema ([#161](https://github.com/bottrall/skyward/issues/161)) ([310eb6e](https://github.com/bottrall/skyward/commit/310eb6e2491bde700d74c6d47eecd10d50a0be62)), closes [#159](https://github.com/bottrall/skyward/issues/159)
* **orm:** roll back a transaction interrupted right after BEGIN ([#160](https://github.com/bottrall/skyward/issues/160)) ([2c617d1](https://github.com/bottrall/skyward/commit/2c617d1979cf41b449dba3975e7e0bccc15c04f3)), closes [#141](https://github.com/bottrall/skyward/issues/141)
* **skyward:** put Falcon in the generated app's default gem group ([#149](https://github.com/bottrall/skyward/issues/149)) ([04ec1a6](https://github.com/bottrall/skyward/commit/04ec1a6949752fbd1fe9ba694c677094ce979624)), closes [#146](https://github.com/bottrall/skyward/issues/146)
* **skyward:** run skyward new's bundle install outside the outer bundle ([#155](https://github.com/bottrall/skyward/issues/155)) ([23cb8eb](https://github.com/bottrall/skyward/commit/23cb8ebc27f5a60b9e5583422aa011626d2d09ac)), closes [#135](https://github.com/bottrall/skyward/issues/135)

## [0.2.0](https://github.com/bottrall/skyward/compare/v0.1.0...v0.2.0) (2026-11-08)


### ⚠ BREAKING CHANGES

* **api,core:** every public constant moves into its gem's namespace, as listed above.

### Features

* **api:** add an error-reporting hook, and backtraces in development ([#84](https://github.com/bottrall/skyward/issues/84)) ([ffeb9d9](https://github.com/bottrall/skyward/commit/ffeb9d95ad77daded640ea34861c91034be3554e)), closes [#38](https://github.com/bottrall/skyward/issues/38)
* **api:** add bad_request, unauthorized, forbidden and redirect ([#89](https://github.com/bottrall/skyward/issues/89)) ([2ca4e38](https://github.com/bottrall/skyward/commit/2ca4e38e3d89ee3cc4db5cf3905a710e250215bc)), closes [#31](https://github.com/bottrall/skyward/issues/31)
* **api:** add middleware with use ([#77](https://github.com/bottrall/skyward/issues/77)) ([fb40c7e](https://github.com/bottrall/skyward/commit/fb40c7e5c89d0748767bd6f5c39d83360e1b5a33))
* **api:** add providers ([#105](https://github.com/bottrall/skyward/issues/105)) ([eede9ef](https://github.com/bottrall/skyward/commit/eede9efc779f4342171e926b6419b8d99c66ad65))
* **api:** add request IDs ([#76](https://github.com/bottrall/skyward/issues/76)) ([3577574](https://github.com/bottrall/skyward/commit/3577574c7c854d1165a68d3719a67c97afb09c18)), closes [#36](https://github.com/bottrall/skyward/issues/36)
* **api:** add skyward check ([#106](https://github.com/bottrall/skyward/issues/106)) ([30f9ea1](https://github.com/bottrall/skyward/commit/30f9ea1f15dbe8a056b32e3fb9b6e03bdc1433b4))
* **api:** add skyward routes and skyward openapi ([#103](https://github.com/bottrall/skyward/issues/103)) ([0f903b1](https://github.com/bottrall/skyward/commit/0f903b15151f109f724b52d2b7d77a67c7e36f8a))
* **api:** add skyward serve ([#80](https://github.com/bottrall/skyward/issues/80)) ([634c627](https://github.com/bottrall/skyward/commit/634c6279a1f803ee03bde70710f11a9c1749be8e)), closes [#39](https://github.com/bottrall/skyward/issues/39)
* **api:** add Skyward::Test.client ([#78](https://github.com/bottrall/skyward/issues/78)) ([94c61c1](https://github.com/bottrall/skyward/commit/94c61c1a29a59fdfb500482cc5e91dda79d7beef)), closes [#26](https://github.com/bottrall/skyward/issues/26)
* **api:** add the request: keyword ([#97](https://github.com/bottrall/skyward/issues/97)) ([88d65bf](https://github.com/bottrall/skyward/commit/88d65bf3a252c457c79ba1b570845b37164ff9bd)), closes [#29](https://github.com/bottrall/skyward/issues/29)
* **api:** add untyped endpoints and strict: ([#101](https://github.com/bottrall/skyward/issues/101)) ([f3d87c7](https://github.com/bottrall/skyward/commit/f3d87c726783cf5f17e28ecc94984e18e9c673d2))
* **api:** answer 405, HEAD and OPTIONS ([#79](https://github.com/bottrall/skyward/issues/79)) ([ccc2588](https://github.com/bottrall/skyward/commit/ccc25883264770bdf36c4407d6349a1164df9acd)), closes [#24](https://github.com/bottrall/skyward/issues/24)
* **api:** build and route an app with Skyward.app ([#75](https://github.com/bottrall/skyward/issues/75)) ([4547dd5](https://github.com/bottrall/skyward/commit/4547dd5036281059dc148321e752693041cf2680)), closes [#20](https://github.com/bottrall/skyward/issues/20)
* **api:** build the OpenAPI 3.1 document ([#99](https://github.com/bottrall/skyward/issues/99)) ([d6cb52c](https://github.com/bottrall/skyward/commit/d6cb52c91656655331fcbe2f7a889709a6c92d2c))
* **api:** check routes and signatures at boot ([#85](https://github.com/bottrall/skyward/issues/85)) ([5408433](https://github.com/bottrall/skyward/commit/540843332ff18dd448d13a0da2c7db7d27f8a6d9)), closes [#21](https://github.com/bottrall/skyward/issues/21)
* **api:** coerce and validate inputs ([#95](https://github.com/bottrall/skyward/issues/95)) ([a599336](https://github.com/bottrall/skyward/commit/a599336bb303107138cbb3ce2eb574232301870c))
* **api:** declare routes on an API class ([#73](https://github.com/bottrall/skyward/issues/73)) ([a6ead24](https://github.com/bottrall/skyward/commit/a6ead249f37e79a4157ce901f4cc9e70080f11fd)), closes [#19](https://github.com/bottrall/skyward/issues/19)
* **api:** log requests as structured JSON, with logger: ([#83](https://github.com/bottrall/skyward/issues/83)) ([7be9dd6](https://github.com/bottrall/skyward/commit/7be9dd693f7a3dd1b47a6aa1cce05388e4150b1b))
* **api:** reload skyward serve on file changes ([#87](https://github.com/bottrall/skyward/issues/87)) ([83f1a21](https://github.com/bottrall/skyward/commit/83f1a21402a79f1df7bc2aa969aab4518ca3ec91)), closes [#41](https://github.com/bottrall/skyward/issues/41)
* **api:** return a Rack triple ([#90](https://github.com/bottrall/skyward/issues/90)) ([50066c5](https://github.com/bottrall/skyward/commit/50066c51ebc12e8e140b169c48154472d4221f61)), closes [#32](https://github.com/bottrall/skyward/issues/32)
* **api:** serialize responses by their declared type ([#88](https://github.com/bottrall/skyward/issues/88)) ([b4e5c3c](https://github.com/bottrall/skyward/commit/b4e5c3c0e08118610dd83d26736e85f3f83436f1))
* **api:** serve /docs with a configurable Scalar source ([#100](https://github.com/bottrall/skyward/issues/100)) ([046584f](https://github.com/bottrall/skyward/commit/046584f60e76d8a91dd826a1fa8baf03403299c9))
* **api:** serve static files with ETags ([#81](https://github.com/bottrall/skyward/issues/81)) ([0109929](https://github.com/bottrall/skyward/commit/01099291bbabe17e3f5b517add947c2b479ff7b2))
* **api:** support Hash[String, T] ([#102](https://github.com/bottrall/skyward/issues/102)) ([d20cf98](https://github.com/bottrall/skyward/commit/d20cf98ce51e966a0b7b14a2bfef24d2de75e664)), closes [#35](https://github.com/bottrall/skyward/issues/35)
* **core:** add the skyward executable and command registry ([#71](https://github.com/bottrall/skyward/issues/71)) ([85644af](https://github.com/bottrall/skyward/commit/85644afc87c23ba012be5849f2d1fe41db2dc04c)), closes [#16](https://github.com/bottrall/skyward/issues/16)
* **core:** load RBS signatures ([#74](https://github.com/bottrall/skyward/issues/74)) ([d662b35](https://github.com/bottrall/skyward/commit/d662b35d025a49cca5fcc292b53beb76ff71d314)), closes [#17](https://github.com/bottrall/skyward/issues/17)
* **core:** read RBS types into values ([#82](https://github.com/bottrall/skyward/issues/82)) ([14f51c4](https://github.com/bottrall/skyward/commit/14f51c405ebc96494915f7d00901d386e07755aa))
* **examples:** add an in-memory todos API as the end-to-end test ([#104](https://github.com/bottrall/skyward/issues/104)) ([f6b52a0](https://github.com/bottrall/skyward/commit/f6b52a03026cffcbc5f1c90fd6178510c2ef1722))


### Bug Fixes

* **api:** bound the size of union mismatch messages in a 422 ([#96](https://github.com/bottrall/skyward/issues/96)) ([cce7f5d](https://github.com/bottrall/skyward/commit/cce7f5d33aceb0df4f81db4134dcf69e53471032)), closes [#91](https://github.com/bottrall/skyward/issues/91)
* **api:** stop nested unions multiplying coercion cost ([#98](https://github.com/bottrall/skyward/issues/98)) ([8cd74a2](https://github.com/bottrall/skyward/commit/8cd74a2acf4c2ec6334444a5d42da5124c58dca9)), closes [#92](https://github.com/bottrall/skyward/issues/92)
* **core:** silence rbs collection warnings in bin/setup ([#108](https://github.com/bottrall/skyward/issues/108)) ([b400cc2](https://github.com/bottrall/skyward/commit/b400cc2e16a46a610846ad2c152f79a257abf43e))


### Code Refactoring

* **api,core:** group skyward-api by feature and keep only gem namespaces under Skyward ([#109](https://github.com/bottrall/skyward/issues/109)) ([b4304ba](https://github.com/bottrall/skyward/commit/b4304ba84f90628a4ede263f5d0b8638d88f607b))

## 0.1.0

### All gems

- The skeleton: every gem builds, installs and loads, and each README describes what's coming. Nothing is usable yet.

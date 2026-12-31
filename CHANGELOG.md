# Changelog

## [2.1.0](https://github.com/uncoverthefuture-org/actions/compare/v2.0.0...v2.1.0) (2026-12-31)


### Features

* support BuildKit secrets in secrets_json ([625fbef](https://github.com/uncoverthefuture-org/actions/commit/625fbefc8b51cdd974f774e878da7da24a488cdd))
* support BuildKit secrets in secrets_json ([2fcce7a](https://github.com/uncoverthefuture-org/actions/commit/2fcce7acc48b2b1857e6363d70903767e7d9adc7))

## [2.0.0](https://github.com/uncoverthefuture-org/actions/compare/v1.16.0...v2.0.0) (2026-12-31)


### ⚠ BREAKING CHANGES

* Pass "*" instead of "all" to select every eligible application.

### Features

* use an asterisk to select all deployment targets ([fea97d8](https://github.com/uncoverthefuture-org/actions/commit/fea97d8474b4dc9eab16b422b5a3def7bf596748))

## [1.16.0](https://github.com/uncoverthefuture-org/actions/compare/v1.15.1...v1.16.0) (2026-12-31)


### Features

* support monorepo container deployments ([a173338](https://github.com/uncoverthefuture-org/actions/commit/a173338a192ae8ddfc9253f6f734d5ca2afb0d4b))
* support monorepo container deployments ([06cb8e0](https://github.com/uncoverthefuture-org/actions/commit/06cb8e0b948b2a5c92e880ef15ff2fba6d59b5f7))

## [1.15.1](https://github.com/uncoverthefuture-org/actions/compare/v1.15.0...v1.15.1) (2026-12-31)


### Bug Fixes

* keep apps online during routed deployments ([04df685](https://github.com/uncoverthefuture-org/actions/commit/04df685f0488e370a33836cd8378795342934e1d))
* keep apps online during routed deployments ([62a68b6](https://github.com/uncoverthefuture-org/actions/commit/62a68b6a0411fea8e643c90d47860d60b130add9))

## [1.15.0](https://github.com/uncoverthefuture-org/actions/compare/v1.14.0...v1.15.0) (2026-12-31)


### Features

* add register-release-image subaction ([eebe56d](https://github.com/uncoverthefuture-org/actions/commit/eebe56d743ed3b3c1515c9a74b85e2807ae6c38e))

## [1.14.0](https://github.com/uncoverthefuture-org/actions/compare/v1.13.0...v1.14.0) (2026-12-30)


### Features

* expose public HTTPS smoke check as a subaction ([007e816](https://github.com/uncoverthefuture-org/actions/commit/007e816403dfee42479886704c027e47b3ccfa8b))


### Bug Fixes

* refresh bundled routes for standalone smoke checks ([04b633b](https://github.com/uncoverthefuture-org/actions/commit/04b633bdbbd0e2c08bafb3a33dce67208594d348))

## [1.13.0](https://github.com/uncoverthefuture-org/actions/compare/v1.12.0...v1.13.0) (2026-12-29)


### Features

* add opt-in public HTTPS deployment smoke checks ([7392169](https://github.com/uncoverthefuture-org/actions/commit/739216923edda881aadc0a5c742d8a44dd5e66df))


### Bug Fixes

* validate smoke URL host and port before deployment ([1e6145e](https://github.com/uncoverthefuture-org/actions/commit/1e6145e3753669f0c8f1468dc79ba692f96e6f19))

## [1.12.0](https://github.com/uncoverthefuture-org/actions/compare/v1.11.0...v1.12.0) (2026-12-29)


### Features

* add opt-in SSH deployment validation ([4239423](https://github.com/uncoverthefuture-org/actions/commit/4239423e354208aee961bf373f3e0400d55f59dc))


### Bug Fixes

* validate opted-in ports as decimal and test public preflight ([d966f70](https://github.com/uncoverthefuture-org/actions/commit/d966f70de765a72d6e2e0a2e012ccecd75542877))

## [1.11.0](https://github.com/uncoverthefuture-org/actions/compare/v1.10.0...v1.11.0) (2026-12-29)


### Features

* add opt-in release image and deployment freshness checks ([52c2997](https://github.com/uncoverthefuture-org/actions/commit/52c2997e9d080cfa81567c871b298c528bf0ff98))


### Bug Fixes

* honor registry settings in release image dispatch ([7352d9e](https://github.com/uncoverthefuture-org/actions/commit/7352d9ef10c126e4043e42c928b05b823e034c51))
* read legacy release image setting from workflow environment ([7ebca28](https://github.com/uncoverthefuture-org/actions/commit/7ebca286629c81f3c3d2f1f76f387b04a862d452))

## [1.10.0](https://github.com/uncoverthefuture-org/actions/compare/v1.9.2...v1.10.0) (2026-12-29)


### Features

* add managed deployment strategies and rollback ([48ba5c8](https://github.com/uncoverthefuture-org/actions/commit/48ba5c8de334db2ea158ff230223e2cdf4a0760b))
* add release checkpoint alongside extract-version ([975e8e3](https://github.com/uncoverthefuture-org/actions/commit/975e8e3b6d811edec4f3267c3e6f975b245e1bea))
* deploy release images by digest ([3945a57](https://github.com/uncoverthefuture-org/actions/commit/3945a57d84003b50c1d1e6c5015178074fa39a3c))


### Bug Fixes

* preserve Quadlet Traefik rules during restart and redeploy ([fc4daee](https://github.com/uncoverthefuture-org/actions/commit/fc4daee87278f1db02dbd954c6ea5a85fbdbc894))

## [1.9.2](https://github.com/uncoverthefuture-org/actions/compare/v1.9.1...v1.9.2) (2026-10-26)


### Bug Fixes

* **compose:** install compose deps early and validate deploy prerequisites ([d42e5af](https://github.com/uncoverthefuture-org/actions/commit/d42e5af26f9fa6d2a68fb8aff64ff11b23e2b4b0))
* **compose:** route compose deployments before single-container steps ([4e3c051](https://github.com/uncoverthefuture-org/actions/commit/4e3c051608f801cebab923c07c26c1997f247849))
* **compose:** skip single-image flow and unblock compose deployments ([8bd47ba](https://github.com/uncoverthefuture-org/actions/commit/8bd47ba4e83d883eb39f32b78a970499c4bb36ed))

## [1.9.1](https://github.com/uncoverthefuture-org/actions/compare/v1.9.0...v1.9.1) (2026-10-16)


### Bug Fixes

* strictly skip single image pull in compose mode ([cbad76e](https://github.com/uncoverthefuture-org/actions/commit/cbad76ec291e520ff6c27f7ad8d7247725f768a3))
* strictly skip single image pull in compose mode ([db93059](https://github.com/uncoverthefuture-org/actions/commit/db93059c6992bfbc60eb7cfc3ac676b07b12dcdf))

## [1.9.0](https://github.com/uncoverthefuture-org/actions/compare/v1.8.1...v1.9.0) (2026-10-16)


### Features

* implement transparent compose mode and validations ([67a9c02](https://github.com/uncoverthefuture-org/actions/commit/67a9c023b3e8c7c8186a740e92bd4c3010368151))
* transparent docker-compose mode ([aa0ffcc](https://github.com/uncoverthefuture-org/actions/commit/aa0ffcc0bb2c16e54e4ee19cdb68ac8d2753214a))


### Bug Fixes

* disable webmin and usermin by default ([64aa348](https://github.com/uncoverthefuture-org/actions/commit/64aa348cb79a293042506eb3d2053858b9331272))
* disable webmin and usermin by default ([612a0d6](https://github.com/uncoverthefuture-org/actions/commit/612a0d6fa5d080d4e49edf546c377576b536dbbd))

## [1.8.1](https://github.com/uncoverthefuture-org/actions/compare/v1.8.0...v1.8.1) (2026-10-16)


### Bug Fixes

* add EOL Ubuntu repository recovery to podman install ([a280f4c](https://github.com/uncoverthefuture-org/actions/commit/a280f4c1e812131d4576601aee3fb65b6ee76b7b))
* add EOL Ubuntu repository recovery to podman install ([beb6c93](https://github.com/uncoverthefuture-org/actions/commit/beb6c93ccb8d20f56985b1202c0bebe7ac927b29))

## [1.8.0](https://github.com/uncoverthefuture-org/actions/compare/v1.7.2...v1.8.0) (2026-10-16)


### Features

* add compose_file_name input and production tips ([275f271](https://github.com/uncoverthefuture-org/actions/commit/275f271913fd2b6f047702b5111a37e4c53025dc))
* implement transparent compose mode with user guidance ([b2e6b37](https://github.com/uncoverthefuture-org/actions/commit/b2e6b376155fc340e670397de5d710b2d0ccd467))
* transparent docker-compose mode ([6a3aec6](https://github.com/uncoverthefuture-org/actions/commit/6a3aec6ee7796dd3b82ad3219fea5afca1a596ae))

## [1.7.2](https://github.com/uncoverthefuture-org/actions/compare/v1.7.1...v1.7.2) (2026-10-14)


### Bug Fixes

* **ssh-container-deploy:** remove duplicate inputs that broke manifest load ([3107190](https://github.com/uncoverthefuture-org/actions/commit/31071905627b371a801eee541730c7159ff258fb))
* **ssh-container-deploy:** remove duplicate inputs that broke manifest load ([a7ca968](https://github.com/uncoverthefuture-org/actions/commit/a7ca968113b5c5112ee98a2d94a496130502cd2b))

## [1.7.1](https://github.com/uncoverthefuture-org/actions/compare/v1.7.0...v1.7.1) (2026-10-12)


### Bug Fixes

* extract version from PR title without v prefix ([28551e9](https://github.com/uncoverthefuture-org/actions/commit/28551e9924b7f11c3aa7176a05d3fa0db95b0cfa))
* extract version from PR title without v prefix (release-please branches) ([4e20c55](https://github.com/uncoverthefuture-org/actions/commit/4e20c554e8c5e422d1940737d6e36e4c15dd11db))

## [1.7.0](https://github.com/uncoverthefuture-org/actions/compare/v1.6.1...v1.7.0) (2026-10-12)


### Features

* add Docker Compose deployment support ([ed776be](https://github.com/uncoverthefuture-org/actions/commit/ed776be043a410251b052a0b9083106a3fc49d48))
* add Docker Compose deployment support ([2ba11b2](https://github.com/uncoverthefuture-org/actions/commit/2ba11b2752317b83db895801d5f46daf1a134e4b))
* add Docker Compose deployment support to ssh-container-deploy ([28da277](https://github.com/uncoverthefuture-org/actions/commit/28da2771ba8f46903a566433c274098885ee1d16))


### Bug Fixes

* extract version from PR title for release-please branches ([9659480](https://github.com/uncoverthefuture-org/actions/commit/9659480d46169cd9b90e7c40d39463e3780fbc8d))
* extract version from PR title for release-please branches without version in name ([fa09728](https://github.com/uncoverthefuture-org/actions/commit/fa097283f5db8fae5420dd0604910895058fac03))

## [1.6.1](https://github.com/uncoverthefuture-org/actions/compare/v1.6.0...v1.6.1) (2026-05-03)


### Bug Fixes

* **compat:** make changes backward-safe for open-source users ([9341a02](https://github.com/uncoverthefuture-org/actions/commit/9341a0207a0d57f775c76991489e0425b5483749))
* **traefik:** default container port to 80 when Traefik is enabled ([d20a054](https://github.com/uncoverthefuture-org/actions/commit/d20a05455be1cfdd386be932000901f86a3a5c2f))
* **traefik:** remove .service from HTTP redirect router, add permanent redirect ([bcb646a](https://github.com/uncoverthefuture-org/actions/commit/bcb646a817459fc9aa795bf3caa49b4851fa1eae))
* **traefik:** remove traefik.docker.network label (causes 502 with Podman) ([e36804e](https://github.com/uncoverthefuture-org/actions/commit/e36804e39521cc73b4d9156ecb1985046b29e836))
* **traefik:** resolve 502 Bad Gateway and optimize Podman labels ([e994a7b](https://github.com/uncoverthefuture-org/actions/commit/e994a7b6867f5b0ab2af177155f0f6afeb50ca74))


### Reverts

* restore auto www-alias detection for apex domains ([2027d29](https://github.com/uncoverthefuture-org/actions/commit/2027d29d98dddb4f86e139eec4db6e880cb0662e))

## [1.6.0](https://github.com/uncoverthefuture-org/actions/compare/v1.5.1...v1.6.0) (2026-04-23)


### Features

* add host_port output to ssh-container-deploy and support non-Traefik deployments ([41a82c4](https://github.com/uncoverthefuture-org/actions/commit/41a82c4800c162cf319889aa7b6e1717ab77eefe))
* enhance Traefik safety and port flexibility for existing web servers ([644cab2](https://github.com/uncoverthefuture-org/actions/commit/644cab24b9e1d7fcde0ec0f1c7605b74b725a94f))
* implement robust branch-based version resolution for main and develop ([6eb348c](https://github.com/uncoverthefuture-org/actions/commit/6eb348c9d0b9f0f1aaf94916f30bc36c63807495))
* robust versioning and enhanced traefik support ([6924407](https://github.com/uncoverthefuture-org/actions/commit/6924407e71cf650a20d7b28327a3cb63e0346931))


### Bug Fixes

* **app:** fix missing SSL parameters in dispatcher ([2adebc7](https://github.com/uncoverthefuture-org/actions/commit/2adebc7221aa2774ec6d75a3316407bef41ea8c3))
* **app:** fix missing SSL parameters in dispatcher and sync script defaults ([7ae5db6](https://github.com/uncoverthefuture-org/actions/commit/7ae5db666b56f0e26f1f1efa0be3fa39c7db077b))
* ensure containers always have working DNS resolution ([a989acc](https://github.com/uncoverthefuture-org/actions/commit/a989acc60316b099e43beab18e53157721f18fc3))
* ensure containers always have working DNS resolution ([4b30409](https://github.com/uncoverthefuture-org/actions/commit/4b30409c256d2979ef11b03496578711a80755ab))
* resolve manifest unknown and dev versioning policy ([df5e9c6](https://github.com/uncoverthefuture-org/actions/commit/df5e9c6f835772ba2d65f9aea3fc1edad44f92c8))
* resolve manifest unknown error and allow no versioning for development ([b5c36fa](https://github.com/uncoverthefuture-org/actions/commit/b5c36fa5d66348398a2fa2664631c6e55a7b8b0f))

## [1.5.1](https://github.com/uncoverthefuture-org/actions/compare/v1.5.0...v1.5.1) (2026-04-08)


### Bug Fixes

* Simplify expressions to use || fallback pattern instead of && || ternary ([4f610a2](https://github.com/uncoverthefuture-org/actions/commit/4f610a23bb1b364147d7cc7983039351efd67f35))

## [1.5.0](https://github.com/uncoverthefuture-org/actions/compare/v1.4.0...v1.5.0) (2026-04-02)


### Features

* add Homebrew tap for UActions ([#47](https://github.com/uncoverthefuture-org/actions/issues/47)) ([c50cc6c](https://github.com/uncoverthefuture-org/actions/commit/c50cc6c3aa5f965290531f7e2a0eab59f0b216ad))


### Bug Fixes

* remove docs.yml and add .opencode to gitignore ([#45](https://github.com/uncoverthefuture-org/actions/issues/45)) ([e0e2a35](https://github.com/uncoverthefuture-org/actions/commit/e0e2a3530ff56174bd6ba41d697748184a520e0f))

## [1.4.0](https://github.com/uncoverthefuture-org/actions/compare/v1.3.1...v1.4.0) (2026-04-02)


### Features

* standalone docs widget for GitHub Pages ([#43](https://github.com/uncoverthefuture-org/actions/issues/43)) ([9317202](https://github.com/uncoverthefuture-org/actions/commit/93172026332ee108e3118f6b6e2af5c512ac245f))

## [1.3.1](https://github.com/uncoverthefuture-org/actions/compare/v1.3.0...v1.3.1) (2026-04-02)


### Bug Fixes

* use corepack instead of yarn, skip scripts on install ([#41](https://github.com/uncoverthefuture-org/actions/issues/41)) ([5f38edc](https://github.com/uncoverthefuture-org/actions/commit/5f38edcd02bdf9c8b6507cba1d886561d627d24f))

## [1.3.0](https://github.com/uncoverthefuture-org/actions/compare/v1.2.1...v1.3.0) (2026-04-02)


### Features

* add yarn + npx support and Jest tests ([#37](https://github.com/uncoverthefuture-org/actions/issues/37)) ([b3cff3e](https://github.com/uncoverthefuture-org/actions/commit/b3cff3e93d66f915c7aa49bc3213d90efacd8dc0))


### Bug Fixes

* update package name to @uncver/actions ([bbe60fb](https://github.com/uncoverthefuture-org/actions/commit/bbe60fb82c012c15af8bc4c5c9c0a1fd546d8e6f))
* update package name to @uncver/actions ([4007f23](https://github.com/uncoverthefuture-org/actions/commit/4007f2324fca4ae8965f55bb5a5da077982d4c4c))

## [1.2.1](https://github.com/uncoverthefuture-org/actions/compare/v1.2.0...v1.2.1) (2026-04-01)


### Bug Fixes

* relax nounset during .env sourcing ([d86e073](https://github.com/uncoverthefuture-org/actions/commit/d86e073cb31bfc3f2c7641b8e13c7d06f37068ba))
* restore deleted docs and deploy-docs.yml changes ([7c908d3](https://github.com/uncoverthefuture-org/actions/commit/7c908d362604c716d9b10e86005316666f0221f1))

## [1.2.0](https://github.com/uncoverthefuture-org/actions/compare/v1.1.2...v1.2.0) (2026-03-27)


### Features

* Docs Pipeline Overlay Migration ([18165b8](https://github.com/uncoverthefuture-org/actions/commit/18165b8b9897028c686a440c643288cd7094233a))
* migrate ui mapping arrays to config ts ([740b6b9](https://github.com/uncoverthefuture-org/actions/commit/740b6b9b1ec01ae416dd7e7a666b7ff3674ece58))
* restructure docs layout to dynamic overlay ([e76bfc7](https://github.com/uncoverthefuture-org/actions/commit/e76bfc7d1bae99ea9e9967dcdd137f299b48f1b4))


### Bug Fixes

* configure PAT for cross-repo sync and set absolute UI routes ([dc19aee](https://github.com/uncoverthefuture-org/actions/commit/dc19aee75230c72d339ce3e443b29cdee60bfce1))
* **docs:** upgrade CDN fonts to HTTPS to bypass Mixed Content blocks and inject router basename to resolve GitHub Pages blank-screen ([c54518a](https://github.com/uncoverthefuture-org/actions/commit/c54518a20d4d22424f20d86eb13f156eba412b7c))
* **docs:** upgrade CDN fonts to HTTPS to bypass Mixed Content blocks and inject router basename to resolve GitHub Pages blank-screen ([71e6b55](https://github.com/uncoverthefuture-org/actions/commit/71e6b55df24ead9d173889e55c03b6eaa6f591fe))
* Enable Cross-Repo Docs Overlay Pipeline ([2b7511f](https://github.com/uncoverthefuture-org/actions/commit/2b7511f729bd87e796090ec06f90147074bd3844))

## [1.1.2](https://github.com/uncoverthefuture-org/actions/compare/v1.1.1...v1.1.2) (2026-03-26)


### Bug Fixes

* **ci:** re-orient docs deployment evaluation to master push contexts to bypass Pages environment pull_request blocks ([eb880f0](https://github.com/uncoverthefuture-org/actions/commit/eb880f02cf7e9a1ad47bd313e56de46a20e09e22))

## [1.1.1](https://github.com/uncoverthefuture-org/actions/compare/v1.1.0...v1.1.1) (2026-03-26)


### Bug Fixes

* **docs:** synchronize yarn.lock after package rename to satisfy stri… ([f71fb8a](https://github.com/uncoverthefuture-org/actions/commit/f71fb8a97745179cd4753f9ac3c4605a8b75b98e))
* **docs:** synchronize yarn.lock after package rename to satisfy strict CI execution ([27b3cb1](https://github.com/uncoverthefuture-org/actions/commit/27b3cb1189cbce81816bae47c5e28078e46b2ee5))

## [1.1.0](https://github.com/uncoverthefuture-org/actions/compare/v1.0.231...v1.1.0) (2026-03-26)


### Features

* add github pages docs deployment workflow and integrate uncover-docs template ([f083df8](https://github.com/uncoverthefuture-org/actions/commit/f083df8c989d09275bb6d52646e2028340ef9a1c))
* **ci:** github pages documentation architecture and release-please automation ([98f6fbe](https://github.com/uncoverthefuture-org/actions/commit/98f6fbe720a736c77809a82d1e6722e77d90b2aa))
* GitHub Pages Documentation Site ([16895ef](https://github.com/uncoverthefuture-org/actions/commit/16895efc291754a905dd89989bbdf81eaaf75ef7))


### Bug Fixes

* **ci:** use github context expression to resolve IDE strict-environment linking ([56e089f](https://github.com/uncoverthefuture-org/actions/commit/56e089f61a1ae77d83d4f698c629695ff4018e98))
* **ci:** wrap environment string in expression to bypass strict linter warnings and restore permissions ([e52831e](https://github.com/uncoverthefuture-org/actions/commit/e52831e4423f1f850e1486108e75fde5b76696d3))
* **deploy:** refine traefik defaults, quadlet ports, and probe timeouts ([d6ccb83](https://github.com/uncoverthefuture-org/actions/commit/d6ccb8368443f8abb2567b6d4e905d46d5c50c80))
* **deploy:** Traefik Deployment Pipeline & Defaults ([28f93f4](https://github.com/uncoverthefuture-org/actions/commit/28f93f49256ac1558de84c73afb74ae1e30f2dd3))
* use dynamic delimiter for github action json parser ([99ae1cc](https://github.com/uncoverthefuture-org/actions/commit/99ae1cc1131c8f9a586d87cd665c3949447cc996))

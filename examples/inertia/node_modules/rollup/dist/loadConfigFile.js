/*
  @license
	Rollup.js v4.70.0
	Fri, 04 Dec 2026 12:46:09 GMT - commit f7026ae74d6bf9927402a937bd7c46e0e927bc63

	https://github.com/rollup/rollup

	Released under the MIT License.
*/
'use strict';

Object.defineProperty(exports, Symbol.toStringTag, { value: 'Module' });

const setEnvironment = require('./shared/setEnvironment.js');
require('node:crypto');
require('node:fs/promises');
require('node:module');
require('node:path');
require('node:process');
require('node:url');
require('./shared/rollup.js');
require('./shared/parseAst.js');
require('./native.js');
require('path');
require('node:perf_hooks');
require('./getLogFilter.js');

const loadConfigFile = async (fileName, commandOptions = {}, watchMode = false) => {
    setEnvironment.setEnvironment(commandOptions.environment);
    return setEnvironment.loadConfigFile(fileName, commandOptions, watchMode);
};

exports.loadConfigFile = loadConfigFile;
//# sourceMappingURL=loadConfigFile.js.map

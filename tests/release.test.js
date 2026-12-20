const { test } = require('node:test');
const assert = require('node:assert/strict');
const { newer, findUpdate } = require('../release');
test('only newer stable versions', () => {
  assert.equal(newer('v1.10.0','1.9.9'),true);
  assert.equal(newer('1.2.0','1.2.0'),false);
  assert.equal(newer('1.1.0','1.2.0'),false);
  assert.equal(newer('1.3.0-beta.1','1.2.0'),false);
});
test('release must be published, official and have uploaded installer', () => {
  const release = {tag_name:'v1.3.0',html_url:'https://github.com/dimabytska-del/Mi-wach/releases/tag/v1.3.0',assets:[{name:'My Watch Installer.exe',state:'uploaded'}]};
  assert.equal(findUpdate(release,'1.2.0').version,'1.3.0');
  assert.equal(findUpdate({...release,prerelease:true},'1.2.0'),null);
  assert.equal(findUpdate({...release,draft:true},'1.2.0'),null);
  assert.equal(findUpdate({...release,html_url:'https://example.com'},'1.2.0'),null);
  assert.equal(findUpdate({...release,assets:[]},'1.2.0'),null);
});

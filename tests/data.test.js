const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
test('editor and settings survive write, reload and verified backup', async () => {
  const temp = await fs.mkdtemp(path.join(os.tmpdir(),'my-watch-test-'));
  try {
    const electron = {
      app: {setAppUserModelId(){}, getPath: key => key==='userData'?path.join(temp,'userData'):temp, requestSingleInstanceLock:()=>false,quit(){}},
      Menu: {setApplicationMenu(){}},
      ipcMain: {handle(){}}
    };
    const code = await fs.readFile(path.join(__dirname,'../main.js'),'utf8');
    const context = vm.createContext({require: name => name==='electron'?electron:name==='./release'?require('../release'):require(name),__dirname:path.join(__dirname,'..'),Buffer,console,URL,process,setTimeout,clearTimeout,setInterval,clearInterval});
    vm.runInContext(code+'\n;globalThis.testApi = {readData,writeData,safetyBackup,checkData,checkEditor,serial,applyInstallMigration};',context);
    const api = context.testApi;
    const data = await api.readData();
    data.language='en';
    data.settings.backgroundUpdates=true;
    data.appMemory.editor = {version:3,width:126,height:294,model:'Xiaomi Mi Band 5',bg:'#101923',bgImg:null,els:[{name:'Clock',type:'clock',x:63,y:45,size:34,color:'#ffffff',bold:true,text:'',src:null}]};
    await api.writeData(data);
    assert.deepEqual(JSON.parse(JSON.stringify(await api.readData())),JSON.parse(JSON.stringify(data)));
    const copy = await api.safetyBackup(data);
    assert.deepEqual(JSON.parse(await fs.readFile(copy,'utf8')).data,JSON.parse(JSON.stringify(data)));
    assert.throws(()=>api.checkEditor({...data.appMemory.editor,width:1001}));
    assert.throws(()=>api.checkData({...data,language:'unknown'}));
    assert.throws(()=>api.checkEditor({...data.appMemory.editor,bgImg:'https://example.com/image.png'}));
    const markerDir = path.join(temp,'My Watch Setup');
    await fs.mkdir(markerDir);
    const marker = path.join(markerDir,'migration-choice.txt');
    const original = path.join(temp,'userData','my-watch-data.json');
    await fs.writeFile(marker,'reuse');
    assert.equal(await api.applyInstallMigration(),'reuse');
    assert.equal((await api.readData()).language,'en');
    await fs.writeFile(marker,'fresh');
    assert.equal(await api.applyInstallMigration(),'fresh');
    assert.equal((await api.readData()).language,'uk');
    await assert.rejects(fs.stat(original), {code:'ENOENT'});
    const previous = (await fs.readdir(path.dirname(original))).find(n=>n.startsWith('my-watch-data.previous-'));
    assert.equal(JSON.parse(await fs.readFile(path.join(path.dirname(original),previous),'utf8')).language,'en');
    const legacy = path.join(temp,'mi-wach','my-watch-data.json');
    await fs.mkdir(path.dirname(legacy));
    await fs.writeFile(legacy,JSON.stringify(data));
    await fs.writeFile(marker,'reuse');
    assert.equal(await api.applyInstallMigration(),'reuse');
    assert.equal((await api.readData()).language,'en');
    assert.equal(JSON.parse(await fs.readFile(legacy,'utf8')).language,'en');
    assert.equal(await api.applyInstallMigration(),null);

  } finally { await fs.rm(temp,{recursive:true,force:true}); }
});

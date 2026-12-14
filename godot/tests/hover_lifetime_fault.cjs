'use strict';
// Test-only faults at the real transport boundary; the product bridge is unchanged.
const fs=require('node:fs'),readline=require('node:readline');
const {handle}=require('../../native/bridge.cjs');
readline.createInterface({input:process.stdin}).on('line',line=>{
  try {
    const request=JSON.parse(line);
    if(request.op==='hover_preview'){
      const path=process.env.NATIVE5525_HOVER_FAULT_FILE;
      const mode=path && fs.existsSync(path) ? fs.readFileSync(path,'utf8').trim() : '';
      if(mode==='eof')process.exit(0);
      if(mode==='timeout')return;
      if(mode==='error')throw new Error('controlled hover error');
    }
    console.log(JSON.stringify(handle(request)));
  } catch(e) {console.log(JSON.stringify({ok:false,error:e.message}));}
});

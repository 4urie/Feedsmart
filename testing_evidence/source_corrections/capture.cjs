const {chromium} = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
(async()=>{
 const dir=process.argv[2];
 const browser=await chromium.launch({channel:'chrome',headless:true});
 try {
 const observations=[];
 for (const [scene,width,height,target] of [
 ['A',800,600,'4.50 / 8 kg'],['B',320,700,'4.50 / 8 kg'],['C',800,600,'4.50 / 8 kg'],['D',800,600,'10.00 / 8 kg'],
 ['sensor-null',320,640,'Feed level unavailable'],['sensor-weight',320,640,'6.40 / 8 kg']]){
 const context=await browser.newContext({viewport:{width,height},deviceScaleFactor:1});
 await context.route('**/*',route=>new URL(route.request().url()).hostname==='127.0.0.1'?route.continue():route.abort());
 const page=await context.newPage();
 page.on('pageerror',err=>console.error(scene,err.message));
 await page.goto('http://127.0.0.1:49263/?scene='+scene);
 await page.waitForSelector('flt-semantics',{state:'attached',timeout:45000});
 const positions=()=>page.evaluate((target)=>Array.from(document.querySelectorAll('flt-semantics')).filter(e=>((e.getAttribute('aria-label')||'')+' '+Array.from(e.childNodes).filter(n=>n.nodeType===3).map(n=>n.textContent).join(' ')).includes(target)).map(e=>({text:e.getAttribute('aria-label')||e.textContent,y:e.getBoundingClientRect().y,bottom:e.getBoundingClientRect().bottom})),target);
 if(scene.startsWith('sensor')){
 await page.waitForTimeout(700);
 await page.mouse.move(150,470);
 await page.mouse.wheel(0,250);
 await page.waitForTimeout(650);
 }else for(let step=0;step<16;step++){
 const list=await positions();
 if(list.some(e=>e.y>=0 && e.bottom<=height && e.bottom>e.y))break;
 if(step===15)throw Error(scene+' label out of view '+JSON.stringify(list)+' '+(await page.locator('body').ariaSnapshot()).slice(0,3500));
 await page.mouse.move(width/2,height*.7);
 await page.mouse.wheel(0,step<3?0:120);
 await page.waitForTimeout(300);
 }
 await page.waitForTimeout(350);
 const snap=await page.locator('body').ariaSnapshot();
 if(scene==='sensor-null' && (!snap.includes(target)||snap.includes('80%')))throw Error('Unexpected 80%');
 if(scene==='sensor-weight' && !snap.includes('80%'))throw Error('Missing 80%');
 await page.screenshot({path:path.join(dir,scene+'.png')});
 observations.push({scene,width,height,chromium:browser.version(),matches:await positions(),semantics:snap});
 console.log(scene,JSON.stringify(await positions()));
 await context.close();
 }
 fs.writeFileSync(path.join(dir,'browser-observations.json'),JSON.stringify(observations,null,2));
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});

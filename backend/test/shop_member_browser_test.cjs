const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm'),crypto=require('node:crypto');
const source=fs.readFileSync(require('node:path').join(__dirname,'../public/shop/shop-member.js'),'utf8');
function browser() {
 const storage=new Map(),calls=[],alerts=[],elements=new Map();
 const ctx={console:{log(){},warn(){},error(){}},URL,URLSearchParams,Date,Uint8Array,crypto:crypto.webcrypto,setTimeout,
  window:{location:{href:'https://shop.example/shop/',search:''},history:{replaceState(){}}},
  localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,String(v)),removeItem:k=>storage.delete(k)},
  document:{getElementById:id=>elements.get(id)||null,querySelector:()=>null},
  currentUser:{},currentMember:null,liffIdToken:null,API_BASE:'/api/v1/shop',
  escapeHtml:s=>String(s),safeHttpUrl:s=>s,
  fetch:async(url,options)=>{calls.push({url,options});return {ok:false,status:401,json:async()=>({error:'Authentication required'})}},
  Swal:{fire:(...args)=>{alerts.push(args);return Promise.resolve({isConfirmed:true,value:{phone:'0812345678',shippingAddress:'new address',gpsLocation:''}})},showLoading(){}}
 };
 vm.createContext(ctx);vm.runInContext(source,ctx);
 const run=code=>vm.runInContext(code,ctx); const flush=()=>new Promise(r=>setTimeout(r,15));
 return {ctx,storage,calls,alerts,elements,run,flush};
}
test('cached personal details do not authenticate',()=>{const b=browser();b.storage.set('smartpos_shop_member_profile',JSON.stringify({name:'Old',phone:'0812345678'}));b.run('loadSavedMemberSession()');assert.equal(b.ctx.currentUser.isLoggedIn,false);assert.equal(b.ctx.currentMember,null)});
test('phone login session is used for protected member APIs',()=>{const b=browser();b.run('acceptMemberResult({memberToken:"sm_token",customer:{id:4,name:"Member",phone:"0812345678",canViewPrice:false,loyaltyLevel:"CONTRACTOR_PRO"}})');assert.equal(b.run('liffBearerHeaders().Authorization'),'Bearer sm_token');assert.equal(b.ctx.currentMember.canViewPrice,false);assert.equal(JSON.parse(b.storage.get('smartpos_shop_member_profile')).loyaltyLevel,'CONTRACTOR_PRO')});
test('LINE-only operations cannot accidentally use phone session',()=>{const b=browser();b.storage.set('smartpos_shop_member_token','sm_token');b.ctx.liffIdToken='line-token';assert.equal(b.run('liffBearerHeaders(true,true).Authorization'),'Bearer line-token')});
test('expired session clears authentication and personal details',async()=>{const b=browser();b.storage.set('smartpos_shop_member_token','expired');b.ctx.currentUser={isLoggedIn:true,name:'Old'};await b.run('fetchCustomerProfile()');assert.equal(b.ctx.currentUser.isLoggedIn,false);assert.equal(b.storage.has('smartpos_shop_member_token'),false)});
test('locked account is not presented as an unknown phone',async()=>{const b=browser();b.ctx.fetch=async()=>({ok:false,status:429,json:async()=>({status:'error',code:'ACCOUNT_LOCKED',message:'Locked'})});await b.run('performPhoneLogin("0812345678","0000")');assert(b.alerts.some(a=>a[0]==='เข้าสู่ระบบไม่สำเร็จ'&&a[1]==='Locked'));assert(!b.alerts.some(a=>a[0]?.title==='ไม่พบเบอร์โทรนี้ในระบบ'))});
test('address rejection never changes local address or reports success',async()=>{const b=browser();b.ctx.currentUser={isLoggedIn:true,phone:'0812345678',shippingAddress:'old address'};b.run('renderMemberProfileView=()=>{}; promptEditDeliveryAddress()');await b.flush();assert.equal(b.ctx.currentUser.shippingAddress,'old address');assert(b.alerts.some(a=>a[0]==='บันทึกไม่สำเร็จ'));assert(!b.alerts.some(a=>a[0]==='บันทึกสำเร็จ'))});
test('retry keeps the same redemption UUID until success',()=>{const b=browser();const a=b.run('pendingMemberRequest("redeem:2",{member:1,rewardId:2})');assert.equal(a,b.run('pendingMemberRequest("redeem:2",{member:1,rewardId:2})'));b.run('finishMemberRequest("redeem:2")');assert.notEqual(a,b.run('pendingMemberRequest("redeem:2",{member:1,rewardId:2})'))});
test('retry UUID is isolated per member',()=>{const b=browser();const a=b.run('pendingMemberRequest("claim:2",{member:1,rewardId:2})');assert.notEqual(a,b.run('pendingMemberRequest("claim:2",{member:2,rewardId:2})'))});
test('UUID fallback uses secure randomness and valid UUID v4 format',()=>{const b=browser();b.ctx.crypto={getRandomValues:array=>crypto.webcrypto.getRandomValues(array)};assert.match(b.run('secureMemberUuid()'),/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/)});
test('pairing requires masked preview and explicit confirmation',async()=>{const b=browser();b.ctx.window.location.href+='?pair=secret';b.ctx.liff={init:async()=>{},isLoggedIn:()=>true,getIDToken:()=> 'line-token'};b.ctx.fetch=async(url,options)=>{b.calls.push({url,options});return {ok:true,json:async()=>url.endsWith('/preview')?{customer:{name:'M***',phoneMasked:'***5678',memberCode:'***12'}}:{success:true}}};b.ctx.Swal.fire=(...args)=>{b.alerts.push(args);return Promise.resolve({isConfirmed:false})};await b.run('handlePairingFromUrl()');assert.equal(b.calls.length,1);assert(b.calls[0].url.endsWith('/preview'));assert.equal(b.calls[0].options.headers.Authorization,'Bearer line-token')});
test('confirmed pairing consumes token then reloads profile',async()=>{const b=browser();b.ctx.window.location.href+='?pair=secret';b.ctx.liff={init:async()=>{},isLoggedIn:()=>true,getIDToken:()=> 'line-token'};b.ctx.fetch=async(url,options)=>{b.calls.push({url,options});return {ok:true,json:async()=>url.endsWith('/preview')?{customer:{name:'M***',phoneMasked:'***5678',memberCode:'***12'}}:url.endsWith('/me')?{exists:true,customer:{id:1,name:'Member'}}:{success:true}}};await b.run('handlePairingFromUrl()');assert.deepEqual(b.calls.map(c=>c.url),['/api/v1/membership-member/pairing/preview','/api/v1/membership-member/pairing/consume','/api/v1/shop-member/me'])});
test('order history requests orders and displays server errors honestly',async()=>{const b=browser();b.elements.set('historyContent',{innerHTML:''});b.ctx.currentUser.isLoggedIn=true;await b.run('loadMemberHistory()');assert.equal(b.calls[0].url,'/api/v1/shop-member/orders');assert.match(b.elements.get('historyContent').innerHTML,/ไม่สามารถโหลด/)});
test('logout suppresses silent reauthentication on next page load',async()=>{const b=browser();b.run('renderMemberProfileView=()=>{}; logoutMember()');await b.flush();assert.equal(b.storage.get('smartpos_shop_logged_out'),'1');b.ctx.liff={init:async()=>{throw Error('must not initialize')}};await b.run('initLiffAuth()');assert.equal(b.ctx.currentUser.isLoggedIn,false)});

test('checkout sends the phone member session instead of relying on LINE token',async()=>{
 const b=browser();
 vm.runInContext(fs.readFileSync(require('node:path').join(__dirname,'../public/shop/cart.js'),'utf8'),b.ctx);
 b.ctx.cart={1:{id:1,name:'Item',price:100,quantity:1}}; b.ctx.cartClientRequestId=null;
 b.ctx.selectedDeliveryType='pickup'; b.ctx.window.crypto=crypto.webcrypto;
 b.ctx.currentUser={isLoggedIn:true}; b.ctx.currentMember={id:4,canViewPrice:true};
 b.storage.set('smartpos_shop_member_token','sm_phone');
 b.elements.set('custNameInput',{value:'Member'}); b.elements.set('custPhoneInput',{value:'0812345678'});
 await b.run('submitOrder()');
 assert.equal(b.calls.length,1); assert.equal(b.calls[0].options.headers.Authorization,'Bearer sm_phone');
 assert.equal(JSON.parse(b.calls[0].options.body).customerPhone,'0812345678');
});

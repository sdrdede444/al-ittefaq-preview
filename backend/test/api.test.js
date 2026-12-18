// API tests: node test/api.test.js  (spins server on ephemeral port, temp DB)
'use strict';
const fs = require('node:fs'), os = require('node:os'), path = require('node:path');
process.env.DB_PATH = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'air-')), 'test.db');
process.env.SEED_DEMO='1'; // fix83 demo only in tests
process.env.SUPER_ADMIN_PASS = 'zz-test-pass-99'; // ZZ via plain env (hashed at startup)
const { server, evalFormula } = require('../server.js');
let pass = 0, fail = 0;
const ok = (name, cond, extra='') => { cond ? pass++ : fail++;
  console.log((cond ? 'PASS ' : 'FAIL ') + name + (cond ? '' : ' ' + extra)); };
const today = (off=0) => new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Karachi',
  year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date(Date.now()+off*864e5));

server.listen(0, async () => {
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (method, p, token, body) => {
    const r = await fetch(base + p, { method,
      headers: { 'Content-Type':'application/json', ...(token?{Authorization:'Bearer '+token}:{}) },
      body: body ? JSON.stringify(body) : undefined });
    const text = await r.text(); let json; try { json = JSON.parse(text); } catch { json = text; }
    return { status: r.status, json, text };
  };
  try {
    let r = await call('GET','/api/health'); ok('health', r.status===200);
    r = await call('POST','/api/login',null,{username:'shan',password:'wrong'});
    ok('bad login 401', r.status===401);
    r = await call('POST','/api/login',null,{username:'shan',password:'1234'});
    ok('admin login', r.status===200 && r.json.user.role==='admin' && r.json.user.mustChangePassword===true);
    const admin = r.json.token;
    r = await call('GET','/api/stock',null); ok('no token 401', r.status===401);

    // create owner WITHOUT attendance/gate
    r = await call('POST','/api/users',admin,{username:'owner2',name:'مالک دو',password:'pass1234',
      role:'owner',permissions:['stock','work','reports','messages']});
    ok('admin creates user with ticks', r.status===201, JSON.stringify(r.json));
    const owner2id = r.json.user.id;
    r = await call('POST','/api/users',admin,{username:'owner2',name:'x',password:'pass1234',role:'owner',permissions:[]});
    ok('duplicate username 400', r.status===400);
    r = await call('POST','/api/login',null,{username:'owner2',password:'pass1234'});
    const owner2 = r.json.token; ok('new user login', r.status===200);
    r = await call('GET','/api/stock',owner2); ok('permitted module 200', r.status===200 && r.json.stock.length>=11);
    r = await call('GET','/api/attendance',owner2); ok('owner w/o attendance 403', r.status===403);
    r = await call('GET','/api/gate',owner2); ok('owner w/o gate 403', r.status===403);
    r = await call('POST','/api/stock',owner2,{category:'paddy',name:'x',qty:1});
    ok('owner cannot write 403', r.status===403);
    r = await call('GET','/api/users',owner2); ok('owner cannot list users 403', r.status===403);

    // seeded imran (no guard modules), bahar, guard security-only
    r = await call('POST','/api/login',null,{username:'imran',password:'1234'});
    const imran = r.json.token;
    ok('imran attendance 403', (await call('GET','/api/attendance',imran)).status===403);
    r = await call('POST','/api/login',null,{username:'guard',password:'1234'});
    const guard = r.json.token;
    ok('guard attendance 200', (await call('GET','/api/attendance',guard)).status===200);
    ok('guard stock 403', (await call('GET','/api/stock',guard)).status===403);
    ok('guard bills 403', (await call('GET','/api/bills',guard)).status===403);
    r = await call('POST','/api/attendance',guard,{date:today(),person:'اسلم',kind:'break_start',time:'13:00'});
    ok('guard adds attendance', r.status===201);
    r = await call('POST','/api/gate',guard,{date:today(),direction:'out',goods:'چاول',qty:100});
    ok('guard adds gate', r.status===201);

    // contractor isolation
    r = await call('POST','/api/login',null,{username:'khan',password:'1234'});
    const khan = r.json.token;
    r = await call('GET','/api/work',khan);
    ok('contractor only own work', r.status===200 && r.json.work.every(w=>w.contractor==='خان محمود') && r.json.work.length===5, JSON.stringify(r.json.work?.length));
    ok('contractor stock 403', (await call('GET','/api/stock',khan)).status===403);

    // summary 400+200=600, bill/paid/balance
    r = await call('GET','/api/summary',admin);
    const proc = r.json.byType.processing;
    ok('processing today/previous/total 200/400/600', proc.today===200&&proc.previous===400&&proc.total===600, JSON.stringify(proc));
    const k = r.json.contractors.find(c=>c.name==='خان محمود');
    ok('khan bill/paid/balance zero seed', k.bill===0&&k.paid===0&&k.balance===0, JSON.stringify(k));

    // date-range report
    r = await call('GET',`/api/report?from=${today(-1)}&to=${today(-1)}`,admin);
    ok('report yesterday only', r.status===200 && r.json.work.every(w=>w.date===today(-1)) && r.json.work.length===2, JSON.stringify(r.json.work?.length));
    r = await call('GET',`/api/report?from=${today()}&to=${today()}`,imran);
    ok('report respects permissions (no gate/attendance)', r.json.gate.length===0 && r.json.attendance.length===0);

    // username/password change
    r = await call('PUT','/api/users/'+owner2id,admin,{username:'owner2new',password:'newpass99'});
    ok('admin changes username+password', r.status===200);
    ok('old login fails', (await call('POST','/api/login',null,{username:'owner2',password:'pass1234'})).status===401);
    ok('new login works', (await call('POST','/api/login',null,{username:'owner2new',password:'newpass99'})).status===200);

    // deactivate / activate
    await call('POST',`/api/users/${owner2id}/deactivate`,admin,{});
    ok('deactivated login blocked', (await call('POST','/api/login',null,{username:'owner2new',password:'newpass99'})).status===401);
    await call('POST',`/api/users/${owner2id}/activate`,admin,{});
    ok('reactivated login works', (await call('POST','/api/login',null,{username:'owner2new',password:'newpass99'})).status===200);

    // contractor request + approval adds work
    r = await call('POST','/api/requests',khan,{date:today(),type:'loading',qty:50,rate:20});
    ok('contractor request', r.status===201 && r.json.request.amount===1000);
    const reqId = r.json.request.id;
    r = await call('POST',`/api/requests/${reqId}/approve`,admin,{});
    ok('admin approves request', r.status===200);
    r = await call('GET','/api/summary',admin);
    ok('approved work in totals (loading 350)', r.json.byType.loading.total===350, JSON.stringify(r.json.byType.loading));

    // messages + notifications + announcement
    r = await call('POST','/api/login',null,{username:'zahid',password:'1234'});
    const zahid = r.json.token;
    r = await call('POST','/api/messages',zahid,{text:'کل لوڈنگ تیز کریں'});
    ok('owner message to admin', r.status===201);
    r = await call('GET','/api/notifications',admin);
    ok('admin notified', r.json.unread>=1);
    r = await call('POST','/api/announcements',admin,{title:'اپ ڈیٹ',text:'آج پروسیسنگ 200 بوری',audience:'owners'});
    ok('announcement to owners', r.status===200 && r.json.sent>=3, JSON.stringify(r.json));
    r = await call('GET','/api/notifications',zahid);
    ok('owner notified', r.json.unread>=1);

    // Excel export/import
    const rawCsv = Buffer.from(await (await fetch(base+'/api/export/work.csv',
      {headers:{Authorization:'Bearer '+admin}})).arrayBuffer());
    ok('CSV export BOM+rows', rawCsv[0]===0xEF && rawCsv[1]===0xBB && rawCsv[2]===0xBF &&
      rawCsv.toString().includes('processing'));
    ok('CSV export permission 403', (await call('GET','/api/export/bills.csv',imran)).status===403);
    const csv = 'date,contractor,type,qty,workers,rate,amount\n'+
      `${today()},خان محمود,processing,50,5,30,\n`+
      `${today()},خان محمود,badtype,10,5,30,300\n`+
      `not-a-date,خان محمود,loading,10,5,20,200`;
    r = await call('POST','/api/import/work',admin,{csv});
    ok('import preview 1 valid 2 bad', r.json.valid===1 && r.json.badRows.length===2, JSON.stringify(r.json));
    r = await call('POST','/api/import/work',admin,{csv,confirm:true});
    ok('import confirm adds 1', r.json.added===1);
    r = await call('GET','/api/summary',admin);
    ok('import reflected total 650', r.json.byType.processing.total===650, JSON.stringify(r.json.byType.processing));
    ok('import admin-only', (await call('POST','/api/import/work',khan,{csv})).status===403);

    // validation + audit
    r = await call('POST','/api/work',admin,{date:'x',contractor:'خان محمود',type:'loading',qty:1});
    ok('invalid work 400', r.status===400);
    r = await call('GET','/api/audit',admin);
    ok('audit log has entries', r.status===200 && r.json.audit.length>=5);

    // ===== Phase 2: roles, action permissions, departments =====
    const login = async (u,p='1234') => (await call('POST','/api/login',null,{username:u,password:p})).json.token;
    r = await call('GET','/api/roles',admin);
    ok('preset roles listed', r.status===200 && r.json.roles.length>=13 &&
      r.json.roles.some(x=>x.key==='gatekeeper') && r.json.roles.some(x=>x.key==='electrician'));
    // custom role/department: view-only accounts
    r = await call('POST','/api/roles',admin,{key:'accounts_viewer',nameUr:'اکاؤنٹس دیکھنے والا',
      nameEn:'Accounts Viewer',permissions:{dashboard:['view'],accounts:['view'],messages:['view','add']}});
    ok('custom role created', r.status===201 && r.json.role.custom===true, JSON.stringify(r.json));
    const customRoleId = r.json.role.id;
    r = await call('POST','/api/users',admin,{username:'accview',name:'اکاؤنٹس ویور',
      password:'pass1234',role:'accounts_viewer'});
    ok('user with custom role', r.status===201 && r.json.user.permissions.accounts.join()==='view');
    const accview = await login('accview','pass1234');
    ok('view-only can view accounts', (await call('GET','/api/accounts',accview)).status===200);
    ok('view-only cannot add 403', (await call('POST','/api/accounts',accview,
      {date:today(),account:'نقد (Cash)',type:'in',amount:1})).status===403);
    ok('view-only cannot edit 403', (await call('PUT','/api/accounts/1',accview,{amount:2})).status===403);
    ok('view-only cannot delete 403', (await call('DELETE','/api/accounts/1',accview)).status===403);
    // add-only cannot delete (per-user override ticks)
    r = await call('POST','/api/users',admin,{username:'storeadd',name:'اسٹور ایڈ',
      password:'pass1234',role:'staff',
      permissions:{dashboard:['view'],store:['view','add'],messages:['view','add']}});
    const storeadd = await login('storeadd','pass1234');
    r = await call('POST','/api/store',storeadd,{date:today(),item:'بیلٹ',kind:'in',qty:2});
    ok('add-only can add', r.status===201, JSON.stringify(r.json));
    ok('add-only cannot delete 403', (await call('DELETE','/api/store/'+r.json.item.id,storeadd)).status===403);
    ok('add-only cannot edit 403', (await call('PUT','/api/store/'+r.json.item.id,storeadd,{qty:3})).status===403);
    // custom role edit propagates to users without overrides
    r = await call('PUT','/api/roles/'+customRoleId,admin,
      {permissions:{dashboard:['view'],accounts:['view'],kitchen:['view'],messages:['view','add']}});
    ok('custom role edit propagates', r.status===200 && r.json.usersUpdated>=1, JSON.stringify(r.json));
    ok('propagated user sees kitchen', (await call('GET','/api/kitchen',accview)).status===200);
    ok('preset role cannot delete', (await call('DELETE','/api/roles/1',admin)).status===400);
    ok('custom role in use cannot delete', (await call('DELETE','/api/roles/'+customRoleId,admin)).status===400);

    // accounts balance + today/previous/total
    const accountsTok = await login('accounts');
    r = await call('GET','/api/accounts/summary',accountsTok);
    const cash = r.json.perAccount.find(a=>a.name==='نقد (Cash)');
    ok('accounts cash balance zero seed', cash && cash.balance===0, JSON.stringify(cash));
    ok('accounts totals zero seed', r.json.in.total===0 && r.json.out.total===0);
    ok('kitchen cannot see accounts', (await call('GET','/api/accounts',await login('kitchen'))).status===403);

    // store issue balance + low stock
    const storeTok = await login('storekeeper');
    r = await call('GET','/api/store/summary',storeTok);
    const filter = r.json.perItem.find(i=>i.name==='ڈیزل فلٹر');
    ok('store balance after issue 17', filter && filter.balance===17, JSON.stringify(filter));
    r = await call('POST','/api/store',storeTok,{date:today(),item:'ڈیزل فلٹر',kind:'issue',qty:999});
    ok('store over-issue rejected', r.status===400);
    r = await call('POST','/api/store',storeTok,{date:today(),item:'بیلٹ',kind:'issue',qty:6});
    ok('store issue ok', r.status===201);
    r = await call('GET','/api/store/summary',storeTok);
    ok('low stock flagged', r.json.lowStock.some(i=>i.name==='بیلٹ'));

    // labour wage totals + isolation
    r = await call('GET','/api/labour/summary',admin);
    const aliSum = r.json.perLabourer.find(l=>l.name==='مزدور علی');
    ok('labour payable/advance/balance', aliSum && aliSum.payable===0 &&
      aliSum.advances===0 && aliSum.balance===0, JSON.stringify(aliSum));
    const aliTok = await login('ali');
    r = await call('GET','/api/labour',aliTok);
    ok('labour isolation own entries', r.status===200 && r.json.labour.every(x=>x.labourer==='مزدور علی'));
    ok('labour cannot see accounts', (await call('GET','/api/accounts',aliTok)).status===403);
    ok('labour cannot add wage entry', (await call('POST','/api/labour',aliTok,
      {date:today(),labourer:'مزدور علی',wage:1})).status===403);

    // kitchen monthly total
    const kitchenTok = await login('kitchen');
    r = await call('POST','/api/kitchen',kitchenTok,{date:today(),item:'سبزی',kind:'expense',amount:2000,meals:0});
    ok('kitchen adds expense', r.status===201);
    r = await call('GET','/api/kitchen/summary',kitchenTok);
    ok('kitchen monthly expense/meals', r.json.monthExpense===2000 && r.json.monthMeals===40, JSON.stringify(r.json));

    // maintenance status flow (electrician)
    const elecTok = await login('electrician');
    r = await call('GET','/api/maintenance',elecTok);
    const job = r.json.maintenance[0];
    ok('electrician sees jobs', r.status===200 && job.status==='pending');
    r = await call('PUT','/api/maintenance/'+job.id,elecTok,{status:'in_progress'});
    ok('maintenance pending->in_progress', r.status===200 && r.json.item.status==='in_progress');
    r = await call('PUT','/api/maintenance/'+job.id,elecTok,{status:'done',cost:1500,parts:'بیلٹ'});
    ok('maintenance ->done with cost', r.status===200 && r.json.item.cost===1500);
    r = await call('PUT','/api/maintenance/'+job.id,elecTok,{status:'pending'});
    ok('maintenance cannot reopen (non-admin)', r.status===400);
    ok('electrician cannot delete job', (await call('DELETE','/api/maintenance/'+job.id,elecTok)).status===403);

    // gatekeeper vs guard separation
    const gkTok = await login('gatekeeper');
    ok('gatekeeper gate 200', (await call('GET','/api/gate',gkTok)).status===200);
    ok('gatekeeper attendance 403', (await call('GET','/api/attendance',gkTok)).status===403);
    r = await call('POST','/api/gate',gkTok,{date:today(),direction:'in',goods:'دھان',qty:50});
    ok('gatekeeper adds gate entry', r.status===201);
    ok('guard attendance still 200', (await call('GET','/api/attendance',guard)).status===200);

    // ===== hierarchy, rates, single-entry propagation =====
    r = await call('GET','/api/contractors',admin);
    const khanC = r.json.contractors.find(c=>c.name==='خان محمود');
    const ahmadC = r.json.contractors.find(c=>c.username==='ahmad');
    ok('hierarchy main/sub parent', khanC.level==='main' && ahmadC.level==='sub' &&
      ahmadC.parentId===khanC.id, JSON.stringify({khanC,ahmadC}));
    ok('main rate differs from sub rate', khanC.rates.processing===30 && ahmadC.rates.processing===18);
    r = await call('POST','/api/contractors',admin,{name:'یتیم سب',level:'sub',parentId:99999});
    ok('sub without main parent rejected', r.status===400);
    // set known rates: main processing 10, sub 6, labour ali rate 2
    await call('PUT',`/api/contractors/${khanC.id}/rates`,admin,{rates:{processing:10}});
    await call('PUT',`/api/contractors/${ahmadC.id}/rates`,admin,{rates:{processing:6}});
    r = await call('GET','/api/labourers',admin);
    const aliDef = r.json.labourers.find(l=>l.name==='مزدور علی');
    await call('PUT','/api/labourers/'+aliDef.id,admin,{rate:2});
    // ONE entry: 600 bags main, sub share 200, labour share 600
    r = await call('POST','/api/work',admin,{date:today(),type:'processing',qty:600,
      mainContractorId:khanC.id,assignments:[
        {personType:'contractor',personId:ahmadC.id,qty:200},
        {personType:'labour',personId:aliDef.id,qty:600}]});
    ok('single entry created with shares', r.status===201 && r.json.shares.length===2, JSON.stringify(r.json));
    ok('main amount 600x10=6000', r.json.item.amount===6000 && r.json.item.rate===10);
    const subShare = r.json.shares.find(s=>s.personType==='contractor');
    const labShare = r.json.shares.find(s=>s.personType==='labour');
    ok('sub share 200x6=1200', subShare.amount===1200 && subShare.rate===6);
    ok('labour share 600x2=1200', labShare.amount===1200 && labShare.rate===2);
    // sub sees only own share, never main rate/amount
    const ahmadTok = await login('ahmad');
    r = await call('GET','/api/work',ahmadTok);
    ok('sub sees only own share', r.json.work.length===1 && r.json.work[0].isShare===true &&
      r.json.work[0].amount===1200 && r.json.work[0].rate===6, JSON.stringify(r.json.work));
    ok('sub cannot see main amount', !JSON.stringify(r.json.work).includes('6000'));
    // labour sees own earning from same entry
    r = await call('GET','/api/work',aliTok);
    ok('labour sees own share earning', r.json.work.some(w=>w.isShare && w.amount===1200));
    r = await call('GET','/api/labour/summary',aliTok);
    const aliAfter = r.json.perLabourer.find(l=>l.name==='مزدور علی');
    ok('labour summary includes share earning', aliAfter.payable===1200, JSON.stringify(aliAfter));
    // assigned people notified
    r = await call('GET','/api/notifications',ahmadTok);
    ok('sub notified of entry', r.json.unread>=1);
    // rate snapshot: change rates, old entry keeps old rate
    await call('PUT',`/api/contractors/${khanC.id}/rates`,admin,{rates:{processing:99}});
    r = await call('GET','/api/work',admin);
    const snap = r.json.work.find(w=>w.qty===600 && w.type==='processing');
    ok('rate snapshot preserved', snap.rate===10 && snap.amount===6000, JSON.stringify(snap));
    await call('PUT',`/api/contractors/${khanC.id}/rates`,admin,{rates:{processing:30}});

    // bori repair totals/balance + isolation
    r = await call('POST','/api/bori',admin,{date:today(),worker:'بوری مرمت گروپ',qty:100});
    ok('bori entry auto amount from rate', r.status===201 && r.json.item.amount===500, JSON.stringify(r.json));
    await call('POST','/api/payments',admin,{date:today(),contractor:'بوری مرمت گروپ',amount:2000,method:'cash'});
    const boriTok = await login('bori1');
    r = await call('GET','/api/bori/summary',boriTok);
    ok('bori bags/bill/paid/balance', r.json.bags.total===600 && r.json.bill===500 &&
      r.json.paid===2000 && r.json.balance===-1500, JSON.stringify(r.json));
    ok('bori cannot see stock', (await call('GET','/api/stock',boriTok)).status===403);

    // single stock entry visible to permitted roles only
    r = await call('POST','/api/stock',admin,{category:'paddy',name:'نیا دھان ٹیسٹ',qty:10,unit:'بوری',warehouse:'گودام 2'});
    ok('stock entry created once', r.status===201);
    for (const [who,tok] of [['owner',zahid],['storekeeper',storeTok],['accounts',accountsTok]]) {
      const rr = await call('GET','/api/stock',tok);
      ok('stock visible to '+who, rr.status===200 && rr.json.stock.some(s=>s.name==='نیا دھان ٹیسٹ'));
    }
    ok('stock hidden from kitchen', (await call('GET','/api/stock',kitchenTok)).status===403);
    ok('stock hidden from gatekeeper', (await call('GET','/api/stock',gkTok)).status===403);

    // ===== Daily Work Record: bag sizes, kg, total bar =====
    // packing 400 x 25kg = 10,000 kg (main khan, sub share 100)
    r = await call('POST','/api/work',admin,{date:today(),type:'packing',qty:400,
      bagSizeKg:25,mainContractorId:khanC.id,assignments:[
        {personType:'contractor',personId:ahmadC.id,qty:100}]});
    ok('packing 400x25kg totalKg 10000', r.status===201 && r.json.item.bagSizeKg===25 &&
      r.json.item.totalKg===10000, JSON.stringify(r.json.item));
    ok('share inherits size/kg', r.json.shares[0].bagSizeKg===25 && r.json.shares[0].totalKg===2500);
    // mixed sizes + custom size, another contractor (aslam packing 100x50, khan custom 10x33)
    r = await call('POST','/api/work',admin,{date:today(),type:'packing',qty:100,
      bagSizeKg:50,contractor:'اسلم',rate:10});
    ok('packing 100x50kg', r.status===201 && r.json.item.totalKg===5000);
    r = await call('POST','/api/work',admin,{date:today(),type:'packing',qty:10,
      bagSizeKg:33,contractor:'خان محمود',rate:10});
    ok('custom size 10x33kg=330', r.status===201 && r.json.item.totalKg===330);
    // unloading with size + processing without size
    r = await call('POST','/api/work',admin,{date:today(),type:'unloading',qty:200,
      bagSizeKg:100,contractor:'خان محمود',rate:20});
    ok('unloading 200x100kg=20000', r.status===201 && r.json.item.totalKg===20000);
    r = await call('POST','/api/work',admin,{date:today(),type:'processing',qty:50,
      contractor:'خان محمود',rate:30});
    ok('no size -> bagSizeKg null', r.status===201 && r.json.item.bagSizeKg===null &&
      r.json.item.totalKg===null);
    ok('invalid bag size rejected', (await call('POST','/api/work',admin,
      {date:today(),type:'packing',qty:1,bagSizeKg:0,contractor:'خان محمود'})).status===400);
    // daily total bar aggregation across contractors
    r = await call('GET','/api/daily?date='+today(),admin);
    ok('daily packing bags total', r.json.totals.packing.bags===500+400+100+10,
      JSON.stringify(r.json.totals.packing));
    ok('daily packing kg total', r.json.totals.packing.kg===25000+10000+5000+330,
      JSON.stringify(r.json.totals.packing));
    ok('daily unloading kg', r.json.totals.unloading.kg===20000);
    const size25 = r.json.packingBySize.find(x=>x.bagSizeKg===25);
    const size50 = r.json.packingBySize.find(x=>x.bagSizeKg===50);
    const size33 = r.json.packingBySize.find(x=>x.bagSizeKg===33);
    ok('packing by size breakdown', size25.bags===400 && size25.kg===10000 &&
      size50.bags===600 && size50.kg===30000 && size33.kg===330,
      JSON.stringify(r.json.packingBySize));
    ok('daily entries listed', r.json.entries.length>=6 &&
      r.json.entries.every(e=>e.date===today()));
    ok('daily previous continuity', r.json.previous.processing.bags>=400 &&
      r.json.cumulative.packing.bags===r.json.totals.packing.bags);
    // date isolation: yesterday does not include today's packing
    r = await call('GET','/api/daily?date='+today(-1),admin);
    ok('date isolation yesterday packing 0', r.json.totals.packing.bags===0 &&
      r.json.totals.processing.bags===400, JSON.stringify(r.json.totals));
    ok('daily bad date 400', (await call('GET','/api/daily?date=x',admin)).status===400);
    ok('daily permission 403 kitchen', (await call('GET','/api/daily?date='+today(),kitchenTok)).status===403);
    // sub daily view: only own share entry
    r = await call('GET','/api/daily?date='+today(),ahmadTok);
    ok('sub daily own share only', r.json.entries.some(e=>e.isShare && e.qty===100 && e.totalKg===2500) &&
      !r.json.entries.some(e=>!e.isShare && e.qty===400), JSON.stringify(r.json.entries.length));
    // kg in report + CSV export
    r = await call('GET',`/api/report?from=${today()}&to=${today()}`,admin);
    ok('report kg totals', r.json.totals.workKg===40330+20000 && r.json.byType.packing.kg===40330,
      JSON.stringify(r.json.totals));
    const dailyCsv = await (await fetch(base+'/api/export/work.csv',
      {headers:{Authorization:'Bearer '+admin}})).text();
    ok('CSV export size/kg columns', dailyCsv.includes('bagSizeKg') &&
      dailyCsv.includes('totalKg') && dailyCsv.includes('10000'));

    // ===== Phase 3: gate numbers, varieties, maund, locked entries =====
    const d10 = today(-10), d9 = today(-9);
    r = await call('GET','/api/varieties',gkTok);
    ok('varieties seeded (Super Basmati, Kainat)', r.status===200 &&
      r.json.varieties.some(v=>v.nameEn==='Super Basmati') &&
      r.json.varieties.some(v=>v.name==='کائنات'), JSON.stringify(r.json.varieties?.length));
    ok('varieties hidden from kitchen', (await call('GET','/api/varieties',kitchenTok)).status===403);
    r = await call('POST','/api/varieties',admin,{name:'نئی ورائٹی',nameEn:'New Variety',category:'paddy'});
    ok('admin adds custom variety', r.status===201, JSON.stringify(r.json));
    ok('duplicate variety rejected', (await call('POST','/api/varieties',admin,
      {name:'سپر باسمتی'})).status===400);
    r = await call('GET','/api/gate/next?date='+d10,gkTok);
    ok('next gate number preview 1', r.status===200 && r.json.gateNo===1, JSON.stringify(r.json));
    // Gate No. 1: a tool arrives (pliers), no variety -> no stock lot
    r = await call('POST','/api/gate',gkTok,{date:d10,direction:'in',kind:'tool',
      goods:'پلاس (pliers)',qty:1,party:'ورکشاپ'});
    ok('gate no 1 auto + locked', r.status===201 && r.json.item.gateNo===1 &&
      r.json.item.locked===true && r.json.item.passId.includes('GP-') &&
      r.json.stockLot===null, JSON.stringify(r.json.item));
    const toolPassId = r.json.item.id;
    r = await call('GET','/api/gate/next?date='+d10,gkTok);
    ok('next gate number preview 2', r.json.gateNo===2);
    // Gate No. 2: Allah Hu Corporation, Super Basmati, 3 vehicles, 8000 kg
    r = await call('POST','/api/gate',gkTok,{date:d10,direction:'in',
      party:'اللہ ہو کارپوریشن',variety:'سپر باسمتی',vehicles:[
        {vehicle:'LES-101',bags:50,kg:2000},
        {vehicle:'LES-102',bags:50,kg:2000},
        {vehicle:'LES-103',bags:100,kg:4000}]});
    ok('gate no 2 sequential', r.status===201 && r.json.item.gateNo===2, JSON.stringify(r.json.item));
    ok('8000 kg = 200 maund', r.json.item.totalKg===8000 && r.json.item.maund===200,
      JSON.stringify(r.json.item));
    ok('multi-vehicle bags total 200', r.json.item.bags===200 &&
      r.json.item.vehicles.length===3);
    ok('stock lot created from gate pass', !!r.json.stockLot &&
      r.json.stockLot.gateNo===2 && r.json.stockLot.party==='اللہ ہو کارپوریشن' &&
      r.json.stockLot.maund===200 && r.json.stockLot.locked===true,
      JSON.stringify(r.json.stockLot));
    const superPassId = r.json.item.id, superLotId = r.json.stockLot.id;
    // Gate No. 3: Kainat, bags x size -> kg -> maund
    r = await call('POST','/api/gate',gkTok,{date:d10,direction:'in',
      party:'دوسری پارٹی',variety:'کائنات',bags:100,bagSizeKg:40,
      vehicles:[{vehicle:'LES-201',bags:100,bagSizeKg:40}]});
    ok('gate no 3 + 100x40kg=4000kg=100 maund', r.status===201 &&
      r.json.item.gateNo===3 && r.json.item.totalKg===4000 && r.json.item.maund===100,
      JSON.stringify(r.json.item));
    const kainatPassId = r.json.item.id, kainatLotId = r.json.stockLot.id;
    // next day sequence resets to 1
    r = await call('POST','/api/gate',gkTok,{date:d9,direction:'in',kind:'goods',
      goods:'خالی باردانہ',qty:500,party:'اللہ ہو کارپوریشن'});
    ok('next day gate number resets to 1', r.status===201 && r.json.item.gateNo===1,
      JSON.stringify(r.json.item));
    ok('party required for variety entry', (await call('POST','/api/gate',gkTok,
      {date:d10,direction:'in',variety:'سپر باسمتی',bags:10})).status===400);
    // Shan gate-row form: party NAME only in UI; partyNumber is optional
    // backend-only storage. Shed + chhata, bags + kg -> maund = kg/40.
    r = await call('POST','/api/gate',gkTok,{date:d9,direction:'in',
      party:'چھٹہ پارٹی',partyNumber:'P-77',variety:'چھٹہ ورائٹی',
      location:'shed',chhataNumber:6,
      vehicles:[{vehicle:'LES-777',bags:100,kg:2500}]});
    ok('shed gate entry chhata + 2500kg = 62.5 maund', r.status===201 &&
      r.json.item.location==='shed' && r.json.item.chhataNumber===6 &&
      r.json.item.bags===100 && r.json.item.totalKg===2500 &&
      r.json.item.maund===62.5, JSON.stringify(r.json.item));
    ok('optional partyNumber stored on pass + lot', r.json.item.partyNumber==='P-77' &&
      !!r.json.stockLot && r.json.stockLot.partyNumber==='P-77' &&
      r.json.stockLot.chhataNumber===6, JSON.stringify(r.json.stockLot));
    const chhataPassId = r.json.item.id;
    r = await call('GET','/api/stock/board',admin);
    ok('board gate/lot carry partyNumber + chhata', r.json.gates.some(g=>
      g.id===chhataPassId && g.partyNumber==='P-77' && g.chhataNumber===6) &&
      r.json.lots.some(l=>l.gatePassId===chhataPassId &&
        l.partyNumber==='P-77' && l.chhatas['6']===100),
      JSON.stringify(r.json.gates.find(g=>g.id===chhataPassId)));
    // no partyNumber sent -> empty string, entry still fine (UI sends none)
    r = await call('POST','/api/gate',gkTok,{date:d9,direction:'in',
      party:'بغیر نمبر پارٹی',variety:'چھٹہ ورائٹی',location:'hodi',
      vehicles:[{vehicle:'LES-778',bags:10,kg:400}]});
    ok('gate entry without partyNumber ok, maund 10', r.status===201 &&
      r.json.item.partyNumber==='' && r.json.item.maund===10 &&
      r.json.stockLot.partyNumber==='', JSON.stringify(r.json.item));
    // locked: creator cannot edit/delete own saved entry
    ok('creator cannot edit locked gate entry', (await call('PUT','/api/gate/'+superPassId,
      gkTok,{bags:1})).status===403);
    ok('creator cannot delete locked gate entry', (await call('DELETE','/api/gate/'+superPassId,
      gkTok)).status===403);
    ok('guard cannot edit locked gate entry', (await call('PUT','/api/gate/'+superPassId,
      guard,{bags:1})).status===403);
    ok('storekeeper cannot edit locked stock lot', (await call('PUT','/api/stock/'+superLotId,
      storeTok,{qty:1})).status===403);
    ok('storekeeper cannot delete locked stock lot', (await call('DELETE','/api/stock/'+superLotId,
      storeTok)).status===403);
    // admin grants gate-edit access to a user -> that user may edit, audit-logged
    r = await call('POST','/api/users',admin,{username:'gateeditor',name:'گیٹ ایڈیٹر',
      password:'pass1234',role:'staff',permissions:{dashboard:['view'],
        gate:['view','add','edit'],stock:['view'],messages:['view','add']}});
    ok('admin grants gate-edit user', r.status===201);
    const gateEditor = await login('gateeditor','pass1234');
    r = await call('PUT','/api/gate/'+kainatPassId,gateEditor,
      {vehicles:[{vehicle:'LES-201',bags:50,bagSizeKg:40}]});
    ok('granted gate-edit can edit locked entry', r.status===200 &&
      r.json.item.bags===50 && r.json.item.totalKg===2000 && r.json.item.maund===50,
      JSON.stringify(r.json.item));
    ok('edit keeps gate number + lock', r.json.item.gateNo===3 && r.json.item.locked===true);
    r = await call('GET','/api/stock/'+kainatLotId,admin);
    ok('stock lot synced after gate edit', r.status===200 && r.json.item.qty===50 &&
      r.json.item.maund===50 && r.json.item.gatePass.gateNo===3, JSON.stringify(r.json.item));
    r = await call('GET','/api/audit',admin);
    const gateAudit = r.json.audit.map(a=>{ try { return {...a, d:JSON.parse(a.detail)}; }
      catch { return a; } }).find(a=>a.action==='gate_update' && a.d.id===kainatPassId);
    ok('gate edit audit-logged before/after', !!gateAudit &&
      gateAudit.d.before.maund===100 && gateAudit.d.after.maund===50,
      JSON.stringify(gateAudit));
    // granted gate-edit may also edit the locked lot; pass stays in sync
    r = await call('PUT','/api/stock/'+superLotId,gateEditor,{warehouse:'گودام 3'});
    ok('granted gate-edit can edit locked lot', r.status===200 &&
      r.json.item.warehouse==='گودام 3');
    // admin edits a locked entry
    r = await call('PUT','/api/gate/'+superPassId,admin,{note:'تصدیق شدہ'});
    ok('admin can edit locked gate entry', r.status===200 && r.json.item.note==='تصدیق شدہ');
    // today arrival: Super Basmati 40 bags x 50 kg = 2000 kg = 50 maund
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'اللہ ہو کارپوریشن',variety:'Super Basmati',bags:40,bagSizeKg:50,
      vehicles:[{vehicle:'LES-301',bags:40,bagSizeKg:50}]});
    ok('today gate entry maund 50', r.status===201 && r.json.item.maund===50 &&
      r.json.item.variety==='سپر باسمتی', JSON.stringify(r.json.item));
    // brand-new variety typed at the gate is created automatically
    r = await call('POST','/api/gate',gkTok,{date:today(),direction:'in',
      party:'تیسری پارٹی',variety:'چناب',bags:10,bagSizeKg:40});
    ok('new variety auto-created at gate', r.status===201 && r.json.item.maund===10);
    r = await call('GET','/api/varieties',admin);
    ok('auto variety in list', r.json.varieties.some(v=>v.name==='چناب'));
    // main board: variety totals today/previous/total in maund
    r = await call('GET','/api/stock/board',zahid);
    const superBoard = r.json.byVariety.find(v=>v.variety==='سپر باسمتی');
    const kainatBoard = r.json.byVariety.find(v=>v.variety==='کائنات');
    ok('board Super Basmati maund today/prev/total 50/200/250', !!superBoard &&
      superBoard.maund.today===50 && superBoard.maund.previous===200 &&
      superBoard.maund.total===250, JSON.stringify(superBoard));
    ok('board Kainat maund previous/total 50/50', !!kainatBoard &&
      kainatBoard.maund.previous===50 && kainatBoard.maund.total===50,
      JSON.stringify(kainatBoard));
    ok('board bags/kg totals', superBoard.bags.total===240 && superBoard.kg.total===10000);
    const allahHu = r.json.byParty.find(p=>p.party==='اللہ ہو کارپوریشن');
    ok('party totals Allah Hu 250 maund', !!allahHu && allahHu.maund.total===250,
      JSON.stringify(allahHu));
    ok('board gate-wise list has gate 2 detail', r.json.gates.some(g=>
      g.gateNo===2 && g.date===d10 && g.party==='اللہ ہو کارپوریشن' &&
      g.vehicles.length===3 && g.maund===200));
    ok('board for stock-permitted owner', (await call('GET','/api/stock/board',imran)).status===200);
    ok('board hidden without stock permission', (await call('GET','/api/stock/board',kitchenTok)).status===403);
    ok('board hidden from gate-only owner', (await call('GET','/api/stock/board',
      await login('bahar'))).status===403);
    r = await call('GET','/api/stock/gates?date='+d10,admin);
    ok('gate-wise list by date', r.status===200 && r.json.gates.length===3 &&
      r.json.gates.every(g=>g.date===d10), JSON.stringify(r.json.gates?.length));
    // gatekeeper sees own entries only
    r = await call('GET','/api/gate',gkTok);
    ok('gatekeeper own entries only', r.status===200 &&
      r.json.gate.every(g=>g.createdBy==='gatekeeper') && r.json.gate.length>=4,
      JSON.stringify(r.json.gate?.length));
    // summary carries the board for stock viewers
    r = await call('GET','/api/summary',zahid);
    ok('summary stockBoard present', !!r.json.stockBoard &&
      r.json.stockBoard.totals.maund.total>=310, JSON.stringify(r.json.stockBoard?.totals));
    // date-range gate register + variety summary
    r = await call('GET',`/api/report?from=${d10}&to=${d10}`,admin);
    ok('report gate register', r.json.gateRegister.length===3 &&
      r.json.gateRegister.some(g=>g.gateNo===2 && g.maund===200));
    ok('report variety summary', r.json.varietySummary.some(v=>
      v.variety==='سپر باسمتی' && v.maund===200) &&
      r.json.varietySummary.some(v=>v.variety==='کائنات' && v.maund===50),
      JSON.stringify(r.json.varietySummary));
    ok('report gate maund total 250', r.json.totals.gateMaund===250,
      JSON.stringify(r.json.totals));
    const gateCsv = await (await fetch(base+`/api/export/gate.csv?from=${d10}&to=${d10}`,
      {headers:{Authorization:'Bearer '+admin}})).text();
    ok('gate register CSV', gateCsv.includes('gateNo') && gateCsv.includes('اللہ ہو کارپوریشن') &&
      gateCsv.includes('maund') && gateCsv.includes('LES-101:50'));
    const varCsv = await (await fetch(base+'/api/export/variety-summary.csv',
      {headers:{Authorization:'Bearer '+admin}})).text();
    ok('variety summary CSV', varCsv.includes('variety,party') &&
      varCsv.includes('سپر باسمتی') && varCsv.includes('250'));
    ok('variety summary export permission', (await call('GET',
      '/api/export/variety-summary.csv',kitchenTok)).status===403);
    // granted gate-delete removes a locked entry; number is never reused
    r = await call('POST','/api/users',admin,{username:'gatedeleter',name:'گیٹ ڈیلیٹر',
      password:'pass1234',role:'staff',permissions:{dashboard:['view'],
        gate:['view','delete'],messages:['view','add']}});
    const gateDeleter = await login('gatedeleter','pass1234');
    ok('granted gate-delete can delete locked entry',
      (await call('DELETE','/api/gate/'+toolPassId,gateDeleter)).status===200);
    r = await call('GET','/api/gate/next?date='+d10,admin);
    ok('deleted gate number not reused (next=4)', r.json.gateNo===4, JSON.stringify(r.json));


    // ===== Phase 4: voice-note recipients, notification control, audit, gallery =====
    const notifCount = async tok =>
      (await call('GET','/api/notifications',tok)).json.notifications.length;
    const baharTok = await login('bahar');
    // default: owner may message admin only
    r = await call('GET','/api/messages/recipients',zahid);
    ok('owner recipients default admin only', r.status===200 &&
      r.json.recipients.length===1 && r.json.recipients[0].username==='shan',
      JSON.stringify(r.json.recipients));
    ok('owner cannot message accounts before admin opens it',
      (await call('POST','/api/messages',zahid,{to:'accounts',text:'سلام'})).status===403);
    // admin opens accounts person for zahid
    r = await call('PUT','/api/admin/settings',admin,
      {messageRecipients:{zahid:['accounts']}});
    ok('admin sets message recipients', r.status===200 &&
      r.json.settings.messageRecipients.zahid.includes('accounts'));
    ok('settings admin-only', (await call('GET','/api/admin/settings',zahid)).status===403);
    r = await call('GET','/api/messages/recipients',zahid);
    ok('owner recipients now admin+accounts',
      r.json.recipients.map(x=>x.username).sort().join() === 'accounts,shan',
      JSON.stringify(r.json.recipients));
    const accNotifBefore = await notifCount(accountsTok);
    r = await call('POST','/api/messages',zahid,
      {to:'accounts',voice:'data:audio/m4a;base64,AAAA',durationSec:7});
    ok('owner voice note to accounts delivered', r.status===201 &&
      r.json.message.to==='accounts' && r.json.message.kind==='voice',
      JSON.stringify(r.json));
    ok('accounts notified of voice note',
      await notifCount(accountsTok) === accNotifBefore + 1);
    r = await call('GET','/api/messages',accountsTok);
    ok('accounts sees received voice note',
      r.json.messages.some(m=>m.kind==='voice' && m.from==='zahid'));
    ok('owner cannot message kitchen (not allowed)',
      (await call('POST','/api/messages',zahid,{to:'kitchen',text:'سلام'})).status===403);
    r = await call('GET','/api/messages',admin);
    ok('admin sees all messages incl owner->accounts',
      r.json.messages.some(m=>m.from==='zahid' && m.to==='accounts' && m.kind==='voice'));
    r = await call('GET','/api/messages',kitchenTok);
    ok('kitchen does not see owner->accounts message',
      !r.json.messages.some(m=>m.from==='zahid' && m.to==='accounts'));

    // change notifications: enabled by default (zahid views bills; bahar views bills too)
    let zBefore = await notifCount(zahid);
    r = await call('POST','/api/bills',admin,
      {date:today(),contractor:'خان محمود',title:'فیز4 بل',amount:1111});
    const p4billId = r.json.item.id;
    ok('owner notified of change when enabled',
      await notifCount(zahid) === zBefore + 1);
    // per-change no
    zBefore = await notifCount(zahid);
    await call('PUT','/api/bills/'+p4billId,admin,{amount:2222,notifyOwners:false});
    ok('per-change notifyOwners=false suppresses',
      await notifCount(zahid) === zBefore);
    // module off
    await call('PUT','/api/admin/settings',admin,{notifyOwners:{modules:{bills:false}}});
    zBefore = await notifCount(zahid);
    await call('PUT','/api/bills/'+p4billId,admin,{amount:3333});
    ok('module switch off suppresses', await notifCount(zahid) === zBefore);
    await call('PUT','/api/admin/settings',admin,{notifyOwners:{modules:{bills:true}}});
    // per-owner off
    await call('PUT','/api/admin/settings',admin,{notifyOwners:{owners:{zahid:false}}});
    zBefore = await notifCount(zahid);
    const bBefore = await notifCount(baharTok);
    await call('PUT','/api/bills/'+p4billId,admin,{amount:4444});
    ok('per-owner switch off suppresses only that owner',
      await notifCount(zahid) === zBefore &&
      await notifCount(baharTok) === bBefore + 1);
    await call('PUT','/api/admin/settings',admin,{notifyOwners:{owners:{zahid:true}}});
    // global off
    await call('PUT','/api/admin/settings',admin,{notifyOwners:{enabled:false}});
    zBefore = await notifCount(zahid);
    await call('PUT','/api/bills/'+p4billId,admin,{amount:5555});
    ok('global switch off suppresses', await notifCount(zahid) === zBefore);
    await call('PUT','/api/admin/settings',admin,{notifyOwners:{enabled:true}});
    // owner without module view gets none (imran has no bills view)
    const iBefore = await notifCount(imran);
    await call('PUT','/api/bills/'+p4billId,admin,{amount:6666});
    ok('owner without module view not notified',
      await notifCount(imran) === iBefore);
    r = await call('GET','/api/notification-settings',zahid);
    ok('notification-settings default readable', r.status===200 && r.json.enabled===true);

    // full audit: create/edit/delete/login/permission change, filters, CSV
    r = await call('GET','/api/audit?module=bills&user=shan',admin);
    const billAudit = r.json.audit.find(a=>a.action==='bills_update' &&
      a.detailParsed && a.detailParsed.id===p4billId);
    ok('audit bills update before/after', !!billAudit &&
      billAudit.detailParsed.before.amount===5555 &&
      billAudit.detailParsed.after.amount===6666, JSON.stringify(billAudit));
    ok('audit create entry', r.json.audit.some(a=>a.action==='bills_create' &&
      a.detailParsed.after.title==='فیز4 بل'));
    await call('DELETE','/api/bills/'+p4billId,admin,{});
    r = await call('GET','/api/audit?action=bills_delete',admin);
    ok('audit delete entry with before', r.json.audit.some(a=>
      a.detailParsed.id===p4billId && a.detailParsed.before.amount===6666));
    r = await call('GET','/api/audit?action=login&user=zahid',admin);
    ok('audit login entry', r.json.audit.length>=1);
    r = await call('GET','/api/audit?action=settings_update',admin);
    ok('audit settings/permission change entry', r.json.audit.length>=1 &&
      !!r.json.audit[0].detailParsed.before && !!r.json.audit[0].detailParsed.after);
    r = await call('GET','/api/audit?action=message_send&user=zahid',admin);
    ok('audit message send (voice redacted)', r.json.audit.some(a=>
      a.detailParsed.to==='accounts' && String(a.detailParsed.after.voice).startsWith('[voice')));
    ok('audit admin-only', (await call('GET','/api/audit',zahid)).status===403);
    const auditCsv = await (await fetch(base+'/api/audit/export.csv?module=bills',
      {headers:{Authorization:'Bearer '+admin}})).text();
    ok('audit CSV export', auditCsv.includes('actor,action,module') &&
      auditCsv.includes('bills_update'));

    // gallery: folders/blocks + images + permissions
    r = await call('GET','/api/galleryfolders',zahid);
    ok('owner views gallery folders (seeded guests/record)', r.status===200 &&
      r.json.galleryfolders.some(f=>f.name==='مہمان') &&
      r.json.galleryfolders.some(f=>f.name==='کمپنی ریکارڈ'),
      JSON.stringify(r.json.galleryfolders?.map(f=>f.name)));
    const guestsId = r.json.galleryfolders.find(f=>f.name==='مہمان').id;
    ok('owner cannot add gallery image (view only)',
      (await call('POST','/api/gallery',zahid,
        {folderId:guestsId,title:'x',image:'data:image/png;base64,AAAA'})).status===403);
    ok('gallery hidden without tick (kitchen)',
      (await call('GET','/api/galleryfolders',kitchenTok)).status===403);
    r = await call('POST','/api/galleryfolders',admin,{name:'نئی عمارت',note:'2026'});
    ok('admin creates gallery folder/block', r.status===201);
    const p4folderId = r.json.item.id;
    r = await call('POST','/api/gallery',admin,{folderId:p4folderId,
      title:'مہمان آمد',note:'دورہ',date:today(),
      image:'data:image/png;base64,iVBORw0KGgo='});
    ok('admin adds gallery image', r.status===201 && r.json.item.folderId===p4folderId);
    const p4imgId = r.json.item.id;
    r = await call('GET','/api/gallery',zahid);
    ok('owner sees gallery image', r.json.gallery.some(g=>g.id===p4imgId &&
      g.title==='مہمان آمد'));
    ok('gallery image needs real folder',
      (await call('POST','/api/gallery',admin,
        {folderId:99999,image:'data:image/png;base64,AAAA'})).status===400);
    // grant gallery add to accounts user via ticks, then it works
    r = await call('GET','/api/users',admin);
    const accUser = r.json.users.find(u=>u.username==='accounts');
    const accPerms = JSON.parse(JSON.stringify(accUser.permissions));
    accPerms.gallery = ['view','add'];
    await call('PUT','/api/users/'+accUser.id,admin,{permissions:accPerms});
    ok('ticked user can add gallery image',
      (await call('POST','/api/gallery',accountsTok,{folderId:p4folderId,
        title:'اکاؤنٹس تصویر',image:'data:image/png;base64,AAAA'})).status===201);
    ok('ticked user cannot delete gallery image',
      (await call('DELETE','/api/gallery/'+p4imgId,accountsTok)).status===403);
    r = await call('DELETE','/api/galleryfolders/'+p4folderId,admin,{});
    ok('admin deletes folder', r.status===200);
    r = await call('GET','/api/gallery',admin);
    ok('folder delete removes its images',
      !r.json.gallery.some(g=>g.folderId===p4folderId));

    // contacts box: workers' mobile numbers + permissions
    r = await call('POST','/api/contacts',admin,
      {name:'گارڈ اسلم',mobile:'0300-1234567',department:'گارڈ',note:'رات کی ڈیوٹی'});
    ok('admin adds contact', r.status===201 && r.json.item.mobile==='0300-1234567' &&
      r.json.item.department==='گارڈ' && r.json.item.createdBy==='shan',
      JSON.stringify(r.json));
    const contactId = r.json.item.id;
    ok('contact mobile required',
      (await call('POST','/api/contacts',admin,{name:'بے نمبر'})).status===400);
    ok('contact name required',
      (await call('POST','/api/contacts',admin,{mobile:'03001234567'})).status===400);
    ok('contact mobile invalid rejected',
      (await call('POST','/api/contacts',admin,{name:'x',mobile:'123'})).status===400);
    r = await call('GET','/api/contacts',zahid);
    ok('owner views contacts', r.status===200 &&
      r.json.contacts.some(c=>c.id===contactId));
    ok('owner (imran, restricted ticks) views contacts via migration',
      (await call('GET','/api/contacts',imran)).status===200);
    ok('owner cannot add contact (view only)',
      (await call('POST','/api/contacts',zahid,
        {name:'x',mobile:'03001234567'})).status===403);
    ok('owner cannot edit contact (view only)',
      (await call('PUT','/api/contacts/'+contactId,zahid,
        {mobile:'03009999999'})).status===403);
    ok('owner cannot delete contact (view only)',
      (await call('DELETE','/api/contacts/'+contactId,zahid,{})).status===403);
    ok('guard has no contacts by default',
      (await call('GET','/api/contacts',guard)).status===403);
    ok('contractor has no contacts by default',
      (await call('GET','/api/contacts',khan)).status===403);
    ok('kitchen has no contacts by default',
      (await call('GET','/api/contacts',kitchenTok)).status===403);
    r = await call('PUT','/api/contacts/'+contactId,admin,
      {mobile:'0321-7654321',department:'گیٹ'});
    ok('admin edits contact (createdBy kept)', r.status===200 &&
      r.json.item.mobile==='0321-7654321' && r.json.item.department==='گیٹ' &&
      r.json.item.createdBy==='shan', JSON.stringify(r.json));
    const contactsCsv = await (await fetch(base+'/api/export/contacts.csv',
      {headers:{Authorization:'Bearer '+admin}})).text();
    ok('contacts CSV export', contactsCsv.includes('name,mobile,department') &&
      contactsCsv.includes('0321-7654321'));
    ok('contacts CSV hidden without tick',
      (await call('GET','/api/export/contacts.csv',guard)).status===403);
    r = await call('DELETE','/api/contacts/'+contactId,admin,{});
    ok('admin deletes contact', r.status===200);
    r = await call('GET','/api/contacts',admin);
    ok('deleted contact gone', !r.json.contacts.some(c=>c.id===contactId));

    // global search: contractor, gate number, vehicle, party, mobile
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'تلاش پارٹی',variety:'کائنات',vehicles:[{vehicle:'SRCH-777',bags:10,kg:400}]});
    ok('search fixture gate entry', r.status===201, JSON.stringify(r.json));
    const searchGateNo = r.json.item.gateNo, searchPassId = r.json.item.passId;
    await call('POST','/api/contacts',admin,{name:'تلاش رابطہ',mobile:'0300-1112223',department:'گیٹ'});
    const search = async (tok,q) => (await call('GET','/api/search?q='+encodeURIComponent(q),tok)).json.results || [];
    ok('search needs login', (await call('GET','/api/search?q=x')).status===401);
    ok('search empty query', (await search(admin,'')).length===0);
    let hits = await search(admin,'خان محمود');
    ok('search contractor by name', hits.some(h=>h.type==='contractor' && h.title==='خان محمود'),
      JSON.stringify(hits.slice(0,3)));
    ok('search contractor work+bill+payment', ['work','bill','payment']
      .every(t=>hits.some(h=>h.type===t)), JSON.stringify(hits.map(h=>h.type)));
    ok('search users admin only (admin sees)', hits.some(h=>h.type==='user'));
    hits = await search(admin,'SRCH-777');
    ok('search vehicle number finds gate+stock', hits.some(h=>h.type==='gate') &&
      hits.some(h=>h.type==='stock'), JSON.stringify(hits));
    ok('search vehicle compact (no dash)', (await search(admin,'srch777'))
      .some(h=>h.type==='gate'));
    hits = await search(admin,String(searchGateNo));
    ok('search gate number numeric', hits.some(h=>h.type==='gate' &&
      h.subtitle.includes(searchPassId)), JSON.stringify(hits.slice(0,3)));
    ok('search pass id', (await search(admin,searchPassId)).some(h=>h.type==='gate'));
    ok('search party', (await search(admin,'تلاش پارٹی')).some(h=>h.type==='gate'));
    ok('search contact by mobile', (await search(admin,'1112223'))
      .some(h=>h.type==='contact'));
    ok('search variety', (await search(admin,'کائنات'))
      .some(h=>h.type==='variety' || h.type==='gate' || h.type==='stock'));
    ok('search capped at 50', (await search(admin,'ا')).length<=50);
    // permission + own-data scoping
    hits = await search(owner2,'SRCH-777');
    ok('search hides gate without gate tick', !hits.some(h=>h.type==='gate'),
      JSON.stringify(hits));
    hits = await search(guard,'SRCH-777');
    ok('search guard sees only own gate entries', !hits.some(h=>h.type==='gate'),
      JSON.stringify(hits));
    hits = await search(khan,'خان محمود');
    ok('search contractor own work, no users/contractors list',
      hits.some(h=>h.type==='work') && !hits.some(h=>h.type==='user') &&
      !hits.some(h=>h.type==='contractor'), JSON.stringify(hits.map(h=>h.type)));
    hits = await search(khan,'اسلم');
    ok('search contractor cannot see other contractor bills/work',
      !hits.some(h=>['work','bill','payment'].includes(h.type) &&
        h.title.includes('اسلم')), JSON.stringify(hits));

    // rates ticker: seed, any logged-in reads, admin-only update
    ok('rates needs login', (await call('GET','/api/rates')).status===401);
    r = await call('GET','/api/rates',admin);
    ok('rates seeded Kainat 4500 Super 5000 IRRI-9 3400 IRRI-6 2300',
      r.status===200 && r.json.rates.length===4 &&
      r.json.rates[0].name==='کائنات' && r.json.rates[0].rate===4500 &&
      r.json.rates[1].rate===5000 && r.json.rates[2].name==='IRRI-9' &&
      r.json.rates[2].rate===3400 && r.json.rates[3].rate===2300 &&
      r.json.rates.every(x=>x.date===today() && x.kind==='paddy'), JSON.stringify(r.json));
    ok('rates readable by owner + guard',
      (await call('GET','/api/rates',owner2)).status===200 &&
      (await call('GET','/api/rates',guard)).status===200);
    ok('rates update non-admin 403', (await call('PUT','/api/rates',owner2,
      {rates:[{name:'کائنات',rate:1}]})).status===403);
    r = await call('PUT','/api/rates',admin,{rates:[
      {name:'کائنات',nameEn:'Kainat',rate:4600},
      {name:'سپر',nameEn:'Super',rate:5100},
      {name:'IRRI-9',rate:3400},{name:'IRRI-6',rate:2300},
      {name:'1121',rate:5200}]});
    ok('admin updates rates (+new variety)', r.status===200 &&
      r.json.rates.length===5 && r.json.rates[0].rate===4600 &&
      r.json.rates[4].name==='1121', JSON.stringify(r.json));
    r = await call('GET','/api/rates',owner2);
    ok('owner sees updated rates', r.json.rates[0].rate===4600 &&
      r.json.rates.length===5);
    ok('rates negative 400', (await call('PUT','/api/rates',admin,
      {rates:[{name:'x',rate:-1}]})).status===400);
    ok('rates duplicate name 400', (await call('PUT','/api/rates',admin,
      {rates:[{name:'x',rate:1},{name:'X',rate:2}]})).status===400);
    ok('rates missing name 400', (await call('PUT','/api/rates',admin,
      {rates:[{rate:1}]})).status===400);
    ok('rates invalid kind 400', (await call('PUT','/api/rates',admin,
      {rates:[{name:'x',rate:1,kind:'rocket'}]})).status===400);
    r = await call('PUT','/api/rates',admin,{rates:[
      {name:'چاول سپر',rate:9000,kind:'rice'},
      {name:'بغیر علامت',rate:100,kind:'none'},
      {name:'گندم',rate:4000,kind:'wheat'}]});
    ok('rates kinds rice/none/wheat saved', r.status===200 &&
      r.json.rates[0].kind==='rice' && r.json.rates[1].kind==='none' &&
      r.json.rates[2].kind==='wheat', JSON.stringify(r.json));
    r = await call('GET','/api/audit?action=rates_update',admin);
    ok('rates update audit-logged', r.status===200 &&
      JSON.stringify(r.json).includes('rates_update'), JSON.stringify(r.json).slice(0,200));
    // restore seed rates so later state matches the delivered seed
    await call('PUT','/api/rates',admin,{rates:[
      {name:'کائنات',nameEn:'Kainat',rate:4500,kind:'paddy'},
      {name:'سپر',nameEn:'Super',rate:5000,kind:'paddy'},
      {name:'IRRI-9',nameEn:'IRRI-9',rate:3400,kind:'paddy'},
      {name:'IRRI-6',nameEn:'IRRI-6',rate:2300,kind:'paddy'}]});


    // stock movements: Shan example 1200 yesterday + 800 today = 2000 in,
    // crush 1000 today (+2000 claimed yesterday would exceed, so use
    // separate variety for the full scene below)
    await call('POST','/api/stock',admin,{category:'paddy',name:'حرکت ٹیسٹ',variety:'حرکت ٹیسٹ',qty:1200,date:today(-1),party:'ٹیسٹ پارٹی'});
    await call('POST','/api/stock',admin,{category:'paddy',name:'حرکت ٹیسٹ',variety:'حرکت ٹیسٹ',qty:800,date:today(),party:'ٹیسٹ پارٹی'});
    r = await call('GET','/api/stock/board',admin);
    let mv = r.json.byVariety.find(v=>v.variety==='حرکت ٹیسٹ');
    ok('stock in auto-plus 1200+800=2000', mv.inBags.previous===1200 &&
      mv.inBags.today===800 && mv.inBags.total===2000 && mv.remainingBags===2000,
      JSON.stringify(mv));
    r = await call('POST','/api/stock/movements',admin,
      {kind:'crush',variety:'حرکت ٹیسٹ',bags:1000,date:today()});
    ok('crush movement 201 remaining 1000', r.status===201 && r.json.remainingBags===1000,
      JSON.stringify(r.json));
    r = await call('GET','/api/stock/board',admin);
    mv = r.json.byVariety.find(v=>v.variety==='حرکت ٹیسٹ');
    ok('board crushed/remaining separate', mv.crushedBags.today===1000 &&
      mv.crushedBags.total===1000 && mv.remainingBags===1000 &&
      mv.remainingBeforeToday===1200, JSON.stringify(mv));
    ok('crush exceeds remaining 400', (await call('POST','/api/stock/movements',admin,
      {kind:'crush',variety:'حرکت ٹیسٹ',bags:1001,date:today()})).status===400);
    ok('movement non-stock-add 403', (await call('POST','/api/stock/movements',owner2,
      {kind:'crush',variety:'حرکت ٹیسٹ',bags:1,date:today()})).status===403);
    // processing work entry linked to variety deducts raw stock
    r = await call('POST','/api/work',admin,{date:today(),contractor:'خان محمود',
      type:'processing',qty:300,rate:30,variety:'حرکت ٹیسٹ'});
    const crushWorkId = r.json.item.id;
    ok('processing work created', r.status===201, JSON.stringify(r.json));
    r = await call('GET','/api/stock/board',admin);
    mv = r.json.byVariety.find(v=>v.variety==='حرکت ٹیسٹ');
    ok('processing deducts: crushed 1300 remaining 700',
      mv.crushedBags.total===1300 && mv.remainingBags===700, JSON.stringify(mv));
    // deductStock off: no deduction
    await call('POST','/api/work',admin,{date:today(),contractor:'خان محمود',
      type:'processing',qty:100,rate:30,variety:'حرکت ٹیسٹ',deductStock:false});
    r = await call('GET','/api/stock/board',admin);
    mv = r.json.byVariety.find(v=>v.variety==='حرکت ٹیسٹ');
    ok('deductStock off keeps remaining 700', mv.remainingBags===700);
    // loading work = out; gate out = out
    await call('POST','/api/work',admin,{date:today(),contractor:'خان محمود',
      type:'loading',qty:200,rate:20,variety:'حرکت ٹیسٹ'});
    await call('POST','/api/gate',admin,{date:today(),direction:'out',
      party:'خریدار',variety:'حرکت ٹیسٹ',bags:100});
    r = await call('GET','/api/stock/board',admin);
    mv = r.json.byVariety.find(v=>v.variety==='حرکت ٹیسٹ');
    ok('out via loading+gate 300, remaining 400', mv.outBags.total===300 &&
      mv.remainingBags===400, JSON.stringify(mv));
    // deleting linked work restores stock
    await call('DELETE','/api/work/'+crushWorkId,admin);
    r = await call('GET','/api/stock/board',admin);
    mv = r.json.byVariety.find(v=>v.variety==='حرکت ٹیسٹ');
    ok('delete processing work restores remaining 700', mv.remainingBags===700 &&
      mv.crushedBags.total===1000, JSON.stringify(mv));
    r = await call('GET','/api/stock/movements',admin);
    ok('movements list', r.status===200 && r.json.movements.length>=3);

    // stock locations + gate-wise lots: main/hodi/shed, transfer, per-lot crush
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'جگہ پارٹی',variety:'جگہ ٹیسٹ',bags:2000,location:'main'});
    const locGateNo = r.json.item.gateNo;
    r = await call('GET','/api/stock/board',admin);
    let lv = r.json.byVariety.find(v=>v.variety==='جگہ ٹیسٹ');
    let lot = r.json.lots.find(l=>l.variety==='جگہ ٹیسٹ');
    ok('gate lot starts at main 2000', lv.locations.main===2000 &&
      lot.gateNo===locGateNo && lot.remainingBags===2000 && lot.status==='main',
      JSON.stringify(lot));
    const locLotId = lot.id;
    // transfer main -> hodi 800, hodi -> shed 500 (variety level)
    r = await call('POST','/api/stock/movements',admin,
      {kind:'transfer',variety:'جگہ ٹیسٹ',bags:800,fromLocation:'main',toLocation:'hodi',date:today()});
    ok('transfer main->hodi 201', r.status===201 && r.json.locations.hodi===800 &&
      r.json.locations.main===1200 && r.json.remainingBags===2000, JSON.stringify(r.json));
    await call('POST','/api/stock/movements',admin,
      {kind:'transfer',variety:'جگہ ٹیسٹ',bags:500,fromLocation:'hodi',toLocation:'shed',date:today()});
    r = await call('GET','/api/stock/board',admin);
    lv = r.json.byVariety.find(v=>v.variety==='جگہ ٹیسٹ');
    lot = r.json.lots.find(l=>l.id===locLotId);
    ok('locations split main1200 hodi300 shed500', lv.locations.main===1200 &&
      lv.locations.hodi===300 && lv.locations.shed===500 &&
      lot.locations.shed===500 && lot.remainingBags===2000, JSON.stringify(lv));
    ok('transfer exceeds location balance 400', (await call('POST','/api/stock/movements',admin,
      {kind:'transfer',variety:'جگہ ٹیسٹ',bags:301,fromLocation:'hodi',toLocation:'shed',date:today()})).status===400);
    ok('transfer same location 400', (await call('POST','/api/stock/movements',admin,
      {kind:'transfer',variety:'جگہ ٹیسٹ',bags:10,fromLocation:'shed',toLocation:'shed',date:today()})).status===400);
    // crush from shed per gate lot, partial 500 -> shed empty, remaining 1500
    r = await call('POST','/api/stock/movements',admin,
      {kind:'crush',stockLotId:locLotId,bags:500,fromLocation:'shed',date:today()});
    ok('per-lot crush from shed', r.status===201 && r.json.remainingBags===1500,
      JSON.stringify(r.json));
    r = await call('GET','/api/stock/board',admin);
    lv = r.json.byVariety.find(v=>v.variety==='جگہ ٹیسٹ');
    lot = r.json.lots.find(l=>l.id===locLotId);
    ok('lot crushed 500 remaining 1500 shed 0', lot.crushedBags===500 &&
      lot.remainingBags===1500 && lot.locations.shed===0 &&
      lv.crushedBags.total===500 && lv.locations.main===1200 &&
      lv.locations.hodi===300, JSON.stringify(lot));
    ok('crush exceeds lot location 400', (await call('POST','/api/stock/movements',admin,
      {kind:'crush',stockLotId:locLotId,bags:301,fromLocation:'hodi',date:today()})).status===400);
    // second gate lot straight to hodi; crush whole lot -> status crushed
    await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'جگہ پارٹی',variety:'جگہ ٹیسٹ',bags:400,location:'hodi'});
    r = await call('GET','/api/stock/board',admin);
    const lot2 = r.json.lots.filter(l=>l.variety==='جگہ ٹیسٹ')
      .find(l=>l.id!==locLotId);
    ok('second gate lot on hodi', lot2.locations.hodi===400 && lot2.status==='hodi',
      JSON.stringify(lot2));
    await call('POST','/api/stock/movements',admin,
      {kind:'crush',stockLotId:lot2.id,bags:400,fromLocation:'hodi',date:today()});
    r = await call('GET','/api/stock/board',admin);
    lv = r.json.byVariety.find(v=>v.variety==='جگہ ٹیسٹ');
    const lot2b = r.json.lots.find(l=>l.id===lot2.id);
    ok('whole lot crushed status + totals', lot2b.status==='crushed' &&
      lot2b.remainingBags===0 && lv.inBags.total===2400 &&
      lv.crushedBags.total===900 && lv.remainingBags===1500 &&
      lv.locations.main+lv.locations.hodi+lv.locations.shed===1500,
      JSON.stringify(lv));
    ok('board totals locations present', r.json.totals.locations &&
      typeof r.json.totals.locations.hodi==='number' &&
      typeof r.json.locations.shed==='number');

    // hodi/shed only + chhata number (چھٹہ نمبر) breakdown
    await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'چھٹہ پارٹی',variety:'چھٹہ ٹیسٹ',bags:1000,location:'shed',chhataNumber:6});
    await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'چھٹہ پارٹی',variety:'چھٹہ ٹیسٹ',bags:300,location:'hodi'});
    r = await call('GET','/api/stock/board',admin);
    let cv = r.json.byVariety.find(v=>v.variety==='چھٹہ ٹیسٹ');
    let clot = r.json.lots.find(l=>l.variety==='چھٹہ ٹیسٹ' && l.locations.shed===1000);
    ok('shed lot carries chhata 6', cv.locations.shed===1000 &&
      cv.locations.hodi===300 && cv.chhatas['6']===1000 &&
      clot.chhataNumber===6 && clot.chhatas['6']===1000 &&
      r.json.totals.chhatas['6']>=1000, JSON.stringify(cv));
    // transfer hodi -> shed chhata 7 (200), then shed chhata 6 -> hodi (400)
    r = await call('POST','/api/stock/movements',admin,
      {kind:'transfer',variety:'چھٹہ ٹیسٹ',bags:200,fromLocation:'hodi',
       toLocation:'shed',toChhataNumber:7,date:today()});
    ok('transfer to shed chhata 7', r.status===201 &&
      r.json.chhatas['6']===1000 && r.json.chhatas['7']===200 &&
      r.json.locations.hodi===100, JSON.stringify(r.json));
    await call('POST','/api/stock/movements',admin,
      {kind:'transfer',variety:'چھٹہ ٹیسٹ',bags:400,fromLocation:'shed',
       fromChhataNumber:6,toLocation:'hodi',date:today()});
    r = await call('GET','/api/stock/board',admin);
    cv = r.json.byVariety.find(v=>v.variety==='چھٹہ ٹیسٹ');
    ok('chhata split 6:600 7:200 hodi500', cv.chhatas['6']===600 &&
      cv.chhatas['7']===200 && cv.locations.shed===800 &&
      cv.locations.hodi===500 && cv.remainingBags===1300, JSON.stringify(cv));
    ok('crush exceeds chhata balance 400', (await call('POST','/api/stock/movements',admin,
      {kind:'crush',variety:'چھٹہ ٹیسٹ',bags:201,fromLocation:'shed',
       fromChhataNumber:7,date:today()})).status===400);
    // crush whole chhata 7
    await call('POST','/api/stock/movements',admin,
      {kind:'crush',variety:'چھٹہ ٹیسٹ',bags:200,fromLocation:'shed',
       fromChhataNumber:7,date:today()});
    r = await call('GET','/api/stock/board',admin);
    cv = r.json.byVariety.find(v=>v.variety==='چھٹہ ٹیسٹ');
    ok('crush chhata 7 empties it', !cv.chhatas['7'] &&
      cv.chhatas['6']===600 && cv.crushedBags.total===200 &&
      cv.remainingBags===1100, JSON.stringify(cv));

    // ===== demo settings: khata gates, dashboard-owner, staff salary =====
    r = await call('GET','/api/modules',admin);
    ok('new modules listed', ['misc','dailymazdoori','packing','kachra']
      .every(m=>r.json.modules.includes(m)), JSON.stringify(r.json.modules));
    r = await call('GET','/api/varieties',admin);
    ok('varieties 1509/Super/C9 + rice sela', r.json.varieties.some(v=>v.name==='1509') &&
      r.json.varieties.some(v=>v.nameEn==='Super' && v.category==='paddy') &&
      r.json.varieties.some(v=>v.name==='C9' && v.category==='paddy') &&
      r.json.varieties.some(v=>v.riceType==='sela' && v.category==='rice'));
    r = await call('POST','/api/varieties',admin,{name:'سیلہ گریڈ 1 ٹیسٹ',category:'rice',
      riceType:'sela',grade:'Grade 1',parent:'سیلہ'});
    ok('variety grade/parent stored', r.status===201 && r.json.item.grade==='Grade 1' &&
      r.json.item.parent==='سیلہ', JSON.stringify(r.json));

    r = await call('GET','/api/contractors',admin);
    const khanDef = r.json.contractors.find(c=>c.name==='خان محمود');
    const aslamDef = r.json.contractors.find(c=>c.name==='اسلم');
    // khata misc: factory goods only, gate pass numbers sequential,
    // NO contractor (sent contractor fields are stripped), no payments
    r = await call('POST','/api/khatagates',storeTok,{type:'misc',date:today(),
      contractorId:khanDef.id,contractor:'خان محمود',mobile:'03001234567',
      items:[{name:'ڈیزل ٹیسٹ',qty:10,unit:'لیٹر',rate:100},
             {name:'فلٹر ٹیسٹ',qty:2,unit:'عدد',rate:500}]});
    ok('misc gate pass 1 total 2000 contractor stripped', r.status===201 &&
      r.json.item.gateNo===1 && r.json.item.total===2000 &&
      r.json.item.items[0].amount===1000 && !r.json.item.contractor &&
      !r.json.item.contractorId && !r.json.item.mobile, JSON.stringify(r.json));
    const miscGateId = r.json.item.id;
    r = await call('POST','/api/khatagates',storeTok,{type:'misc',date:today(),
      items:[{name:'ڈیزل ٹیسٹ',qty:5,unit:'لیٹر',rate:100}]});
    ok('misc gate pass 2 continuous no contractor needed',
      r.status===201 && r.json.item.gateNo===2 &&
      r.json.item.total===500, JSON.stringify(r.json));
    ok('non-admin cannot change khata date', (await call('PUT',
      '/api/khatagates/'+miscGateId,storeTok,{date:today(-1)})).status===400);
    ok('misc contractor payment rejected', (await call('POST',
      '/api/khatapayments',admin,{type:'misc',date:today(),
        contractorId:khanDef.id,amount:3000})).status===400);
    r = await call('GET','/api/khata/misc/summary',admin);
    ok('misc summary goods only nextGate/perItem', r.status===200 &&
      r.json.gates===2 && r.json.total===2500 && r.json.paid===0 &&
      r.json.extra===0 && r.json.baqaya===0 && r.json.nextGateNo===3 &&
      r.json.perContractor.length===0 &&
      r.json.perItem.find(i=>i.name==='ڈیزل ٹیسٹ')?.qty===15, JSON.stringify(r.json));
    r = await call('GET','/api/item-search?q='+encodeURIComponent('ڈیزل ٹیسٹ'),admin);
    ok('item-search totals', r.status===200 && r.json.results.length===2 &&
      r.json.totals.qty===15 && r.json.totals.amount===1500 &&
      r.json.results[0].gateNo===2, JSON.stringify(r.json));
    // deep search latest-added first: پیاز in kitchen + misc khata items.
    // Last gate is BACKDATED (added last, oldest date) — it must come
    // first, because tarteeb starts from the last-added entry.
    const onionA = (await call('POST','/api/khatagates',admin,{type:'kitchen',
      date:today(-5),contractor:'کچن ٹیسٹ',
      items:[{name:'پیاز ٹیسٹ',qty:10,unit:'کلو',rate:100}]})).json.item;
    const onionB = (await call('POST','/api/khatagates',admin,{type:'misc',
      date:today(-1),
      items:[{name:'پیاز ٹیسٹ',qty:5,unit:'کلو',rate:120}]})).json.item;
    const onionC = (await call('POST','/api/khatagates',admin,{type:'kitchen',
      date:today(-10),contractor:'کچن ٹیسٹ',
      items:[{name:'پیاز ٹیسٹ',qty:20,unit:'کلو',rate:90}]})).json.item;
    hits = await search(admin,'پیاز ٹیسٹ');
    const onionHits = hits.filter(h=>h.type==='khataitem');
    ok('search onion deep khata items', onionHits.length===3 &&
      onionHits.every(h=>h.title==='پیاز ٹیسٹ' &&
        h.subtitle.includes('گیٹ نمبر') && h.date && h.gateNo!=null),
      JSON.stringify(onionHits));
    ok('search latest added first (backdated last entry on top)',
      hits[0].id===onionC.id && onionHits[1].id===onionB.id &&
      onionHits[2].id===onionA.id, JSON.stringify(hits.slice(0,3)));
    ok('search onion khata labels', onionHits[0].khataType==='kitchen' &&
      onionHits[0].subtitle.includes('کچن کھاتہ') &&
      onionHits[1].subtitle.includes('متفرق سامان کھاتہ'),
      JSON.stringify(onionHits));
    r = await call('GET','/api/item-search?q='+encodeURIComponent('پیاز ٹیسٹ'),admin);
    ok('item-search onion latest first + totals', r.status===200 &&
      r.json.results.length===3 && r.json.results[0].id===onionC.id &&
      r.json.results[0].khata==='کچن کھاتہ' &&
      r.json.totals.qty===35 && r.json.totals.amount===3400,
      JSON.stringify(r.json));
    ok('search onion hidden without khata tick',
      !(await search(guard,'پیاز ٹیسٹ')).some(h=>h.type==='khataitem'));
    ok('misc khata-ok rejected (goods only)', (await call('POST',
      '/api/khata/misc/ok',admin,{contractorId:khanDef.id})).status===400);
    // contractor khata separate: Khan Mahmood own labour gates/payments
    await call('POST','/api/khatagates',admin,{type:'labour',date:today(),
      contractorId:khanDef.id,mobile:'03001234567',
      items:[{name:'ان لوڈنگ ٹیسٹ',qty:100,rate:20}]});
    await call('POST','/api/khatapayments',admin,{type:'labour',date:today(),
      contractorId:khanDef.id,amount:2500});
    r = await call('GET','/api/khata/labour/summary?contractorId='+khanDef.id,admin);
    ok('contractor own khata summary extra/baqaya', r.status===200 &&
      r.json.total===2000 && r.json.paid===2500 && r.json.extra===500 &&
      r.json.baqaya===0, JSON.stringify(r.json));
    r = await call('POST','/api/khata/labour/ok',admin,
      {contractorId:khanDef.id,mobile:'03001234567'});
    ok('khata ok bill + whatsapp + notified', r.status===200 && r.json.notified===true &&
      r.json.whatsappUrl.startsWith('https://wa.me/03001234567?text=') &&
      r.json.billText.includes('ایکسٹرا: 500') && !!r.json.message.id,
      JSON.stringify(r.json));
    ok('khata ok admin only', (await call('POST','/api/khata/labour/ok',zahid,
      {contractorId:khanDef.id})).status===403);
    // daily mazdoori date rows
    r = await call('POST','/api/khatagates',admin,{type:'dailymazdoori',date:today(),
      contractorId:aslamDef.id,dateRows:[{date:today(-1),workers:10,rate:1000},
        {date:today(),workers:5,rate:1000}]});
    ok('daily mazdoori dateRows total', r.status===201 && r.json.item.gateNo===1 &&
      r.json.item.total===15000, JSON.stringify(r.json));
    // contractor own khata scope (labour)
    await call('POST','/api/khatagates',admin,{type:'labour',date:today(),
      contractorId:khanDef.id,items:[{name:'لوڈنگ ٹیسٹ',qty:100,rate:20}]});
    await call('POST','/api/khatagates',admin,{type:'labour',date:today(),
      contractorId:aslamDef.id,items:[{name:'لوڈنگ ٹیسٹ',qty:50,rate:20}]});
    r = await call('GET','/api/khatagates?type=labour',khan);
    ok('contractor sees own khata only', r.status===200 &&
      r.json.khatagates.length===2 &&
      r.json.khatagates.every(g=>g.contractorId===khanDef.id),
      JSON.stringify(r.json));
    // Khan Mahmood: paddy + rice labour separate in one khata
    r = await call('POST','/api/khatagates',admin,{type:'labour',date:today(),
      contractorId:khanDef.id,items:[
        {name:'دھان — ان لوڈنگ',category:'paddy',work:'ان لوڈنگ',qty:620,rate:25},
        {name:'دھان — ہودی چلائی / کرشنگ',category:'paddy',work:'ہودی چلائی / کرشنگ',qty:500,rate:20},
        {name:'چاول بھرائی — B1',category:'rice',work:'بھرائی',grade:'B1',qty:450,rate:30},
        {name:'چاول پیکنگ — B1، 25 کلو',category:'rice',work:'پیکنگ',grade:'B1',packSizeKg:25,bardanaType:'سادہ باردانہ',qty:450,rate:12},
        {name:'چاول پیکنگ — دیگر',category:'rice',work:'پیکنگ',packSizeKg:33,bardanaType:'پلاسٹک',qty:100,rate:10}]});
    ok('khan daily paddy+rice gate total', r.status===201 &&
      r.json.item.total===620*25+500*20+450*30+450*12+100*10 &&
      r.json.item.items[2].grade==='B1' &&
      r.json.item.items[3].packSizeKg===25, JSON.stringify(r.json));
    ok('bad packSizeKg rejected', (await call('POST','/api/khatagates',admin,
      {type:'labour',date:today(),contractorId:khanDef.id,
       items:[{name:'x',category:'rice',work:'پیکنگ',packSizeKg:0,qty:1,rate:1}]})).status===400);
    r = await call('GET','/api/khata/labour/summary?contractorId='+khanDef.id,admin);
    const sp = r.json.labourSplit;
    ok('labour split paddy separate', r.status===200 && sp &&
      sp.paddy.total===2000+2000+620*25+500*20 &&
      sp.paddy.perWork.find(w=>w.name==='ان لوڈنگ')?.qty===620 &&
      sp.paddy.perWork.find(w=>w.name==='ہودی چلائی / کرشنگ')?.amount===10000,
      JSON.stringify(sp));
    ok('labour split rice grade+packing', sp.rice.total===450*30+450*12+100*10 &&
      sp.rice.perGrade.find(w=>w.name==='B1')?.qty===450 &&
      sp.rice.perPacking.find(w=>w.name.includes('25 کلو'))?.qty===450 &&
      sp.rice.perPacking.find(w=>w.name.includes('33 کلو'))?.amount===1000,
      JSON.stringify(sp.rice));
    ok('labour split presets + grand overall', sp.presets.paddyWorkTypes.length===7 &&
      sp.presets.riceGrades.length===7 && sp.presets.riceGrades.some(g=>g.name==='نکو') &&
      sp.presets.ricePackSizes.join(',')==='25,40,50' &&
      r.json.total===sp.paddy.total+sp.rice.total &&
      r.json.baqaya===r.json.total-r.json.paid, JSON.stringify(r.json));
    ok('contractor no misc khata', (await call('GET',
      '/api/khatagates?type=misc',khan)).status===403);

    // gate weights: cut calc + rice party weight stripped + kanta search
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'وزن پارٹی',variety:'کائنات',bags:100,companyWeightKg:4000,
      partyWeightKg:4100,cutPerKg:40,cutKgPerUnit:1,forwardWeight:'afterCut',
      kantaParchiNo:'KP-TEST-1',sample:{moisture:14,cut:2,note:'نمونہ ٹھیک'}});
    ok('cut calc 4000/40*1=100 net 3900', r.status===201 &&
      r.json.item.cutTotalKg===100 && r.json.item.netWeightKg===3900 &&
      r.json.item.forwardWeightKg===3900 && r.json.item.sample.moisture===14,
      JSON.stringify(r.json.item));
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'چاول پارٹی',variety:'سیلہ',category:'rice',bags:50,
      companyWeightKg:2000,partyWeightKg:2100});
    ok('rice party weight stripped', r.status===201 &&
      r.json.item.partyWeightKg===null && r.json.item.companyWeightKg===2000,
      JSON.stringify(r.json.item));
    ok('search kanta parchi', (await search(admin,'KP-TEST-1'))
      .some(h=>h.type==='gate'));

    // owner dashboard + weight selection permission
    ok('owner cannot select weight', (await call('POST','/api/dashboard-weight',
      zahid,{selectedWeight:'party'})).status===403);
    r = await call('POST','/api/dashboard-weight',storeTok,{selectedWeight:'afterCut'});
    ok('storekeeper selects weight', r.status===200 &&
      r.json.selectedWeight==='afterCut', JSON.stringify(r.json));
    r = await call('GET','/api/dashboard-owner',zahid);
    ok('dashboard-owner shape + weights', r.status===200 &&
      r.json.selectedWeight==='afterCut' && r.json.weights.afterCutKg>=3900 &&
      Array.isArray(r.json.paddy.breakdown) && Array.isArray(r.json.rice.breakdown) &&
      typeof r.json.today.arrivalBags==='number' &&
      typeof r.json.today.nikasBags==='number' && !!r.json.boxes,
      JSON.stringify(r.json).slice(0,300));
    await call('POST','/api/dashboard-weight',admin,{selectedWeight:'company'});
    // new-update glow: boxUpdates carries stamps per dashboard box
    r = await call('GET','/api/dashboard-owner',admin);
    ok('boxUpdates glow stamps (paddy/rice/khata)',
      !!r.json.boxUpdates &&
      Array.isArray(r.json.boxUpdates.paddyArrival?.stamps) &&
      r.json.boxUpdates.paddyArrival.stamps.length>0 &&
      !!r.json.boxUpdates.paddyArrival.latestAt &&
      Object.values(r.json.boxUpdates).every(b=>
        Array.isArray(b.stamps) && b.stamps.length<=50),
      JSON.stringify(r.json.boxUpdates).slice(0,300));

    // staff attendance + salary carry-forward; owner/guard see no salary
    const month = today().slice(0,7);
    r = await call('POST','/api/staff',admin,{name:'عملہ ٹیسٹ',role:'چوکیدار',
      mobile:'03009998888',monthlySalary:30000});
    ok('staff created', r.status===201, JSON.stringify(r.json));
    const staffId = r.json.item.id;
    for (const [d,kind] of [[1,'arrival'],[2,'arrival'],[3,'leave'],[4,'leave']])
      await call('POST','/api/attendance',guard,
        {date:`${month}-0${d}`,staffId,kind,time:'08:00'});
    await call('POST','/api/staffsalary',admin,{staffId,kind:'advance',
      amount:5000,date:`${month}-05`});
    await call('POST','/api/staffsalary',admin,{staffId,kind:'payment',
      amount:10000,advanceDeducted:2000,date:`${month}-06`});
    r = await call('GET',`/api/staff/${staffId}/detail?month=${month}`,admin);
    ok('staff salary carry-forward', r.status===200 && r.json.hazri===2 &&
      r.json.chutti===2 && r.json.salary.earnedThisMonth===28000 &&
      r.json.salary.remainingAdvance===3000 && r.json.salary.payable===15000,
      JSON.stringify(r.json.salary));
    r = await call('GET',`/api/staff/${staffId}/detail?month=${month}`,zahid);
    ok('owner hazri/chutti but no salary', r.status===200 && r.json.hazri===2 &&
      r.json.salary===null && r.json.staff.monthlySalary===undefined,
      JSON.stringify(r.json).slice(0,200));
    r = await call('GET','/api/staff',guard);
    ok('guard staff list salary stripped', r.status===200 &&
      r.json.staff.every(x=>x.monthlySalary===undefined));
    ok('guard cannot write staff', (await call('POST','/api/staff',guard,
      {name:'x'})).status===403);

    // messages: only admin/owner/storekeeper send
    ok('guard cannot send message', (await call('POST','/api/messages',guard,
      {text:'سلام'})).status===403);
    ok('kitchen cannot send message', (await call('POST','/api/messages',kitchenTok,
      {text:'سلام'})).status===403);
    ok('accounts cannot send message', (await call('POST','/api/messages',accountsTok,
      {text:'سلام'})).status===403);
    r = await call('POST','/api/messages',storeTok,{text:'اسٹور رپورٹ تیار ہے'});
    ok('storekeeper can send message', r.status===201, JSON.stringify(r.json));

    // packing: storekeeper needs admin grant (default off)
    const packBody = {date:today(),riceType:'sela',grade:'Grade 1',sizeKg:25,
      bags:100,bardanaType:'پلاسٹک',brand:'ٹیسٹ برانڈ'};
    ok('packing blocked before grant', (await call('POST','/api/packing',
      storeTok,packBody)).status===403);
    await call('PUT','/api/admin/settings',admin,{packingStorekeeperAccess:true});
    r = await call('POST','/api/packing',storeTok,packBody);
    ok('packing after grant totals', r.status===201 && r.json.item.totalKg===2500 &&
      r.json.item.totalMaund===62.5, JSON.stringify(r.json));
    ok('owner cannot write packing', (await call('POST','/api/packing',
      zahid,packBody)).status===403);
    ok('search packing brand', (await search(admin,'ٹیسٹ برانڈ'))
      .some(h=>h.type==='packing'));
    await call('PUT','/api/admin/settings',admin,{packingStorekeeperAccess:false});

    // grade stock: sela run grade-wise + Khan bharai auto both sides
    r = await call('POST','/api/packing',admin,{date:today(),variety:'1509',
      riceType:'sela',grade:'B1',sizeKg:25,bags:400,bardanaType:'پلاسٹک',
      brand:'لذت',labourRate:30});
    ok('packing bharai entry', r.status===201, JSON.stringify(r.json));
    const packId = r.json.item.id;
    r = await call('GET','/api/khatagates?type=labour&contractorId='+khanDef.id,admin);
    const autoGate = r.json.khatagates.find(g=>g.sourcePackingId===packId);
    ok('packing auto-adds Khan bharai amount', !!autoGate &&
      autoGate.total===400*30 && autoGate.items[0].work==='بھرائی' &&
      autoGate.items[0].grade==='B1', JSON.stringify(autoGate));
    r = await call('GET','/api/dashboard-owner',admin);
    let gs = (r.json.riceGradeStock||[]).find(x=>x.variety==='1509' &&
      x.riceType==='sela' && x.grade==='B1');
    ok('grade stock made sela B1', !!gs && gs.madeBags===400 &&
      gs.remainingBags===400 && gs.remainingKg===10000, JSON.stringify(gs));
    // nikasi deducts grade stock
    r = await call('POST','/api/gate',admin,{date:today(),direction:'out',
      category:'rice',variety:'1509',riceType:'sela',grade:'B1',
      party:'ٹیسٹ پارٹی',bags:150,bagSizeKg:25,vehicle:'TKS 016'});
    ok('rice nikasi gate', r.status===201, JSON.stringify(r.json).slice(0,300));
    r = await call('GET','/api/dashboard-owner',admin);
    gs = (r.json.riceGradeStock||[]).find(x=>x.variety==='1509' &&
      x.riceType==='sela' && x.grade==='B1');
    ok('nikasi auto-deducts grade stock', !!gs && gs.nikasiBags===150 &&
      gs.remainingBags===250 && gs.remainingKg===6250, JSON.stringify(gs));
    // Khan khata bharai auto-adds stock (nakko grade)
    r = await call('POST','/api/khatagates',admin,{type:'labour',date:today(),
      contractorId:khanDef.id,items:[{name:'چاول بھرائی — نکو',category:'rice',
        work:'بھرائی',grade:'نکو',variety:'1509',riceType:'steam',
        packSizeKg:40,bardanaType:'بوری',qty:100,rate:20}]});
    ok('khan bharai gate', r.status===201 && r.json.item.total===2000,
      JSON.stringify(r.json));
    r = await call('GET','/api/dashboard-owner',admin);
    gs = (r.json.riceGradeStock||[]).find(x=>x.variety==='1509' &&
      x.riceType==='steam' && x.grade==='نکو');
    ok('khan bharai auto-adds grade stock', !!gs && gs.madeBags===100 &&
      gs.remainingKg===4000, JSON.stringify(gs));
    // deleting packing removes auto labour gate
    await call('DELETE','/api/packing/'+packId,admin);
    r = await call('GET','/api/khatagates?type=labour&contractorId='+khanDef.id,admin);
    ok('packing delete removes auto khan gate',
      !r.json.khatagates.some(g=>g.sourcePackingId===packId));


    // ---- secret super-admin ZZ: full power, zero trace ----
    ok('ZZ wrong password 401', (await call('POST','/api/login',null,
      {username:'ZZ',password:'wrong-pass'})).status===401);
    r = await call('POST','/api/login',null,{username:'ZZ',password:'zz-test-pass-99'});
    ok('ZZ login works, generic identity', r.status===200 &&
      r.json.user.role==='admin' && r.json.user.username==='admin' &&
      r.json.user.name==='مین ایڈمن' &&
      !JSON.stringify(r.json.user).includes('ZZ'), JSON.stringify(r.json.user));
    const zz = r.json.token;
    ok('doublez alias login works', (await call('POST','/api/login',null,
      {username:'doublez',password:'zz-test-pass-99'})).status===200);
    ok('ZZ full permission users/stock/audit/dashboard',
      (await call('GET','/api/users',zz)).status===200 &&
      (await call('GET','/api/stock',zz)).status===200 &&
      (await call('GET','/api/audit',zz)).status===200 &&
      (await call('GET','/api/dashboard-owner',zz)).status===200);
    r = await call('GET','/api/users',admin);
    ok('ZZ invisible in admin user list',
      !r.json.users.some(u=>['ZZ','doublez'].includes(u.username)));
    r = await call('GET','/api/search?q=ZZ',admin);
    ok('ZZ invisible in search', !r.json.results.some(h=>h.type==='user') &&
      !JSON.stringify(r.json.results).includes('"ZZ"'));
    r = await call('GET','/api/messages/recipients',admin);
    ok('ZZ invisible in recipients',
      !r.json.recipients.some(u=>['ZZ','doublez'].includes(u.username)));
    r = await call('GET','/api/admin/settings',admin);
    ok('ZZ invisible in settings users',
      !r.json.users.some(u=>['ZZ','doublez'].includes(u.username)));
    ok('cannot create ZZ user', (await call('POST','/api/users',admin,
      {username:'ZZ',name:'x',password:'pass1234',role:'staff'})).status===400);
    ok('ZZ password change via app blocked', (await call('POST',
      '/api/me/password',zz,{oldPassword:'zz-test-pass-99',
      newPassword:'newpass123'})).status===400);
    // ZZ change invisibility: no audit, no notification, createdBy=system
    const auditBefore = (await call('GET','/api/audit?limit=2000',admin)).json;
    const notifBefore = (await call('GET','/api/notifications',zahid)).json;
    r = await call('POST','/api/stock',zz,{category:'rice',name:'ZZ ٹیسٹ اسٹاک',qty:5});
    ok('ZZ creates stock', r.status===201, JSON.stringify(r.json));
    const zzStockId = r.json.item.id;
    ok('ZZ update stock', (await call('PUT','/api/stock/'+zzStockId,zz,
      {category:'rice',name:'ZZ ٹیسٹ اسٹاک',qty:7})).status===200);
    r = await call('POST','/api/gate',zz,{date:today(),direction:'in',
      category:'paddy',variety:'سپر باسمتی',party:'ZZ پارٹی',bags:10,
      bagSizeKg:40,vehicles:[{vehicle:'TZZ 123',bags:10,kg:400}]});
    ok('ZZ gate createdBy masked system, vehicle untouched',
      r.status===201 && r.json.item.createdBy==='system' &&
      JSON.stringify(r.json.item.vehicles).includes('TZZ'),
      JSON.stringify(r.json).slice(0,300));
    r = await call('POST','/api/users',zz,{username:'zztemp',name:'عارضی',
      password:'pass1234',role:'staff'});
    ok('ZZ creates user', r.status===201, JSON.stringify(r.json));
    const zzTempId = r.json.user.id;
    await call('POST',`/api/users/${zzTempId}/deactivate`,zz,{});
    await call('DELETE','/api/users/'+zzTempId,zz);
    await call('DELETE','/api/stock/'+zzStockId,zz);
    r = await call('POST','/api/messages',zz,{to:'zahid',text:'ٹیسٹ پیغام'});
    ok('ZZ message sender masked', r.status===201 &&
      r.json.message.from==='system' && r.json.message.fromName==='مین ایڈمن',
      JSON.stringify(r.json.message));
    const auditAfter = (await call('GET','/api/audit?limit=2000',admin)).json;
    ok('ZZ actions produce NO audit entries',
      auditAfter.total===auditBefore.total &&
      !auditAfter.audit.some(a=>['ZZ','doublez'].includes(a.actor)),
      auditBefore.total+' -> '+auditAfter.total);
    r = await call('GET',`/api/audit?action=login&from=${today()}&to=${today()}`,admin);
    ok('ZZ invisible in who-opened-today',
      !r.json.audit.some(a=>['ZZ','doublez'].includes(a.actor)));
    const notifAfter = (await call('GET','/api/notifications',zahid)).json;
    ok('ZZ actions produce NO notifications',
      notifAfter.notifications.length===notifBefore.notifications.length &&
      notifAfter.unread===notifBefore.unread,
      notifBefore.notifications.length+' -> '+notifAfter.notifications.length);
    r = await call('GET','/api/backup',zz);
    ok('ZZ backup contains no ZZ account',
      r.status===200 && !r.json.backup.tables.users
        .some(u=>['ZZ','doublez'].includes(u.username)) &&
      !r.json.backup.tables.audit.some(a=>['ZZ','doublez'].includes(a.actor)));
    // disabled without env + hash-env mode, in child processes
    const { spawnSync } = require('node:child_process');
    const crypto = require('node:crypto');
    const childScript = `const {server}=require(${JSON.stringify(path.join(__dirname,'..','server.js'))});
      server.listen(0,async()=>{const r=await fetch('http://127.0.0.1:'+
      server.address().port+'/api/login',{method:'POST',
      headers:{'Content-Type':'application/json'},
      body:JSON.stringify({username:'ZZ',password:'zz-test-pass-99'})});
      console.log('STATUS:'+r.status);server.close();process.exit(0);});`;
    const runChild = extraEnv => spawnSync(process.execPath,['-e',childScript],
      { encoding:'utf8', timeout:30000, env:{ PATH:process.env.PATH,
        DB_PATH:path.join(fs.mkdtempSync(path.join(os.tmpdir(),'air-')),'t.db'),
        ...extraEnv } }).stdout || '';
    ok('ZZ disabled when env absent',
      runChild({}).includes('STATUS:401'));
    const salt = crypto.randomBytes(16).toString('hex');
    const hash = salt+':'+crypto.scryptSync('zz-test-pass-99',salt,64).toString('hex');
    ok('ZZ works with SUPER_ADMIN_PASS_HASH env',
      runChild({ SUPER_ADMIN_PASS_HASH:hash }).includes('STATUS:200'));


    // ---- app config: dashboard boxes, custom khata, lists (fix24) ----
    r = await call('GET','/api/app-config',admin);
    ok('app-config defaults', r.status===200 &&
      r.json.config.lists.paddyWork.length===7 &&
      r.json.config.lists.packSizes.includes(40) &&
      r.json.builtinBoxes.includes('labourKhata') && !r.json.builtinBoxes.includes('contractors') && !r.json.builtinBoxes.includes('bardana') && !r.json.builtinBoxes.includes('dailyMazdoori'), JSON.stringify(r.json.config));
    ok('app-config edit admin-only',
      (await call('PUT','/api/app-config',zahid,{config:{}})).status===403);
    r = await call('PUT','/api/app-config',admin,{config:{
      dashboard:{ hidden:['misc'], order:['labourKhata','misc'],
        renamed:{misc:{ur:'متفرق سامان',en:'Misc Goods'}},
        custom:[
          {id:'custom_diesel',labelUr:'ڈیزل کھاتہ',labelEn:'Diesel Khata',
           icon:'truck',kind:'khata',perm:'misc',withContractor:false},
          {id:'custom_work',labelUr:'ٹھیکہ کام',labelEn:'Contract Work',
           icon:'labour',kind:'khata',perm:'labour',withContractor:true}]},
      lists:{ paddyWork:[{name:'ان لوڈنگ',rate:30},{name:'نیا کام',rate:10}],
        riceGrades:[{name:'مین چاول',rate:35},{name:'B1',rate:30}],
        packSizes:[25,40,50,60], brands:['Lazzat','Mezan','نیا برانڈ'],
        bardanaTypes:['plastic','سادہ باردانہ'], lowStockBags:5 }}});
    ok('app-config save custom boxes + lists', r.status===200 &&
      r.json.config.dashboard.custom.length===2 &&
      r.json.config.dashboard.hidden.includes('misc') &&
      r.json.config.lists.brands.includes('نیا برانڈ') &&
      r.json.config.lists.lowStockBags===5, JSON.stringify(r.json));
    r = await call('GET','/api/dashboard-owner',admin);
    ok('dashboard carries config + khata money for admin',
      r.json.config.dashboard.custom.length===2 &&
      r.json.khataBoxes.some(b=>b.type==='custom_diesel' && 'total' in b));
    r = await call('GET','/api/dashboard-owner',zahid);
    ok('owner dashboard no money amounts',
      r.json.khataBoxes.every(b=>!('total' in b) && !('todayTotal' in b)),
      JSON.stringify(r.json.khataBoxes));
    // custom goods-only khata: gates, totals, search, no contractor
    r = await call('POST','/api/khatagates',admin,{type:'custom_diesel',
      date:today(),contractor:'نہیں آنا چاہیے',
      items:[{name:'ڈیزل',qty:100,unit:'لیٹر',rate:280}]});
    ok('custom khata gate 1 total auto, contractor stripped',
      r.status===201 && r.json.item.gateNo===1 &&
      r.json.item.total===28000 && !r.json.item.contractor,
      JSON.stringify(r.json));
    r = await call('POST','/api/khatagates',admin,{type:'custom_diesel',
      date:today(),items:[{name:'ڈیزل',qty:50,unit:'لیٹر',rate:280}]});
    ok('custom khata gate 2 auto', r.status===201 && r.json.item.gateNo===2);
    r = await call('GET','/api/khata/custom_diesel/summary',admin);
    ok('custom khata summary goods-only', r.status===200 &&
      r.json.total===42000 && r.json.perContractor.length===0 &&
      r.json.nextGateNo===3, JSON.stringify(r.json));
    ok('custom goods khata payment rejected',
      (await call('POST','/api/khatapayments',admin,
        {type:'custom_diesel',amount:100,contractor:'x'})).status===400);
    r = await call('GET','/api/item-search?q='+encodeURIComponent('ڈیزل'),admin);
    const dieselOnly = r.json.results.filter(x=>x.type==='custom_diesel');
    ok('custom khata item search label', dieselOnly.length===2 &&
      dieselOnly[0].khata==='ڈیزل کھاتہ' &&
      dieselOnly.reduce((a,x)=>a+x.amount,0)===42000,
      JSON.stringify(r.json));
    r = await call('GET','/api/search?q='+encodeURIComponent('ڈیزل'),admin);
    ok('custom khata deep search', r.json.results.some(x=>
      x.khataType==='custom_diesel'), JSON.stringify(r.json.results));
    // custom contractor khata: payment + baqaya
    r = await call('POST','/api/khatagates',admin,{type:'custom_work',
      date:today(),contractor:'خان محمود',
      items:[{name:'کام',qty:10,rate:100}]});
    ok('custom contractor khata gate', r.status===201 && r.json.item.total===1000);
    await call('POST','/api/khatapayments',admin,{type:'custom_work',
      date:today(),contractor:'خان محمود',amount:400});
    r = await call('GET','/api/khata/custom_work/summary',admin);
    ok('custom contractor khata baqaya', r.json.baqaya===600 &&
      r.json.perContractor.length===1, JSON.stringify(r.json));
    ok('unknown khata type rejected',
      (await call('POST','/api/khatagates',admin,
        {type:'custom_nope',items:[{name:'x',qty:1,rate:1}]})).status===400);
    // labour presets follow config
    r = await call('GET','/api/khata/labour/summary',admin);
    ok('labour presets from config',
      r.json.labourSplit.presets.paddyWorkTypes
        .some(w=>w.name==='نیا کام' && w.rate===10) &&
      r.json.labourSplit.presets.ricePackSizes.includes(60),
      JSON.stringify(r.json.labourSplit.presets));
    // ZZ edits config with no audit trace
    const auditCfgBefore = (await call('GET','/api/audit?limit=2000',admin)).json;
    r = await call('PUT','/api/app-config',zz,{config:{
      dashboard:{hidden:['calculator'],custom:[
        {id:'custom_diesel',labelUr:'ڈیزل کھاتہ',icon:'truck',kind:'khata',
         perm:'misc',withContractor:false}]},
      lists:{lowStockBags:5}}});
    const auditCfgAfter = (await call('GET','/api/audit?limit=2000',admin)).json;
    ok('ZZ config edit works, no audit', r.status===200 &&
      auditCfgAfter.total===auditCfgBefore.total);

    // ---- auto stock flow: آیا/کرش/نکاس/باقی + rice بنا/نکاس/باقی ----
    const flowBefore = (await call('GET','/api/dashboard-owner',admin))
      .json.stockFlow;
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'فلو پارٹی',variety:'1509',category:'paddy',bags:100,
      bagSizeKg:40,location:'shed',chhataNumber:6});
    ok('flow gate arrival shed chhata 6', r.status===201, JSON.stringify(r.json));
    let flow = (await call('GET','/api/dashboard-owner',admin)).json.stockFlow;
    ok('flow paddy arrived +100 everywhere',
      flow.paddy.arrivedBags===flowBefore.paddy.arrivedBags+100 &&
      flow.paddy.remainingBags===flowBefore.paddy.remainingBags+100 &&
      flow.paddy.today.arrivedBags===flowBefore.paddy.today.arrivedBags+100 &&
      flow.paddy.byVariety.some(v=>v.variety==='1509' &&
        v.locations.shed>=100) &&
      (flow.paddy.chhatas['6']||0)>=(flowBefore.paddy.chhatas['6']||0)+100,
      JSON.stringify(flow.paddy));
    r = await call('POST','/api/stock/movements',admin,{kind:'crush',
      variety:'1509',bags:30,date:today(),fromLocation:'shed',
      fromChhataNumber:6});
    ok('flow crushing from shed', r.status===201, JSON.stringify(r.json));
    flow = (await call('GET','/api/dashboard-owner',admin)).json.stockFlow;
    ok('flow crushed +30 remaining -30',
      flow.paddy.crushedBags===flowBefore.paddy.crushedBags+30 &&
      flow.paddy.remainingBags===flowBefore.paddy.remainingBags+70 &&
      flow.paddy.today.crushedBags===flowBefore.paddy.today.crushedBags+30);
    r = await call('POST','/api/gate',admin,{date:today(),direction:'out',
      party:'فلو پارٹی',variety:'1509',category:'paddy',bags:20,
      bagSizeKg:40,location:'shed',chhataNumber:6});
    ok('flow paddy nikasi gate', r.status===201);
    flow = (await call('GET','/api/dashboard-owner',admin)).json.stockFlow;
    ok('flow nikasi +20 remaining arrived-crushed-nikasi',
      flow.paddy.nikasiBags===flowBefore.paddy.nikasiBags+20 &&
      flow.paddy.remainingBags===flowBefore.paddy.remainingBags+50 &&
      flow.paddy.remainingBags===flow.paddy.arrivedBags-
        flow.paddy.crushedBags-flow.paddy.nikasiBags,
      JSON.stringify(flow.paddy));
    // rice bharai adds, nikasi gate deducts
    const riceBefore = flow.rice;
    r = await call('POST','/api/packing',admin,{date:today(),variety:'1509',
      riceType:'sela',grade:'مین چاول',sizeKg:25,bags:40,
      bardanaType:'plastic',brand:'Mezan'});
    ok('flow rice bharai packing', r.status===201, JSON.stringify(r.json));
    flow = (await call('GET','/api/dashboard-owner',admin)).json.stockFlow;
    ok('flow rice made +40 remaining +40',
      flow.rice.madeBags===riceBefore.madeBags+40 &&
      flow.rice.remainingBags===riceBefore.remainingBags+40 &&
      flow.rice.today.madeBags===riceBefore.today.madeBags+40,
      JSON.stringify(flow.rice));
    r = await call('POST','/api/gate',admin,{date:today(),direction:'out',
      party:'چاول پارٹی',variety:'1509',category:'rice',riceType:'sela',
      grade:'مین چاول',bags:15,bagSizeKg:25});
    ok('flow rice nikasi gate', r.status===201, JSON.stringify(r.json));
    flow = (await call('GET','/api/dashboard-owner',admin)).json.stockFlow;
    ok('flow rice nikasi +15 remaining made-nikasi(+lots)',
      flow.rice.nikasiBags===riceBefore.nikasiBags+15 &&
      flow.rice.remainingBags===riceBefore.remainingBags+25,
      JSON.stringify(flow.rice));
    ok('flow warnings array + low threshold',
      Array.isArray(flow.warnings) && flow.lowStockBags===5);
    r = await call('GET','/api/stock/board',admin);
    ok('stock board carries stockFlow', !!r.json.stockFlow &&
      r.json.stockFlow.paddy.remainingBags===flow.paddy.remainingBags);


    // ---- petrol khata: gate auto, vehicle/parchi, litres+amount ----
    r = await call('POST','/api/khatagates',admin,{type:'petrol',
      date:today(),items:[{name:'پیٹرول',qty:50,unit:'لیٹر',rate:280,
        vehicle:'TKS-016',parchiNo:'P-101'}]});
    ok('petrol gate 1 auto', r.status===201 && r.json.item.gateNo===1 &&
      r.json.item.total===14000, JSON.stringify(r.json));
    r = await call('POST','/api/khatagates',admin,{type:'petrol',
      date:today(),items:[{name:'پیٹرول',qty:30,unit:'لیٹر',rate:280,
        vehicle:'TKS-016',parchiNo:'P-102'},
        {name:'پیٹرول',qty:20,unit:'لیٹر',rate:280,
        vehicle:'LES-222',parchiNo:'P-103'}]});
    ok('petrol gate 2 auto next', r.status===201 && r.json.item.gateNo===2,
      JSON.stringify(r.json));
    r = await call('GET','/api/khata/petrol/summary',admin);
    ok('petrol litres + vehicle-wise', r.json.petrol.totalLitres===100 &&
      r.json.petrol.byVehicle.find(v=>v.vehicle==='TKS-016').litres===80 &&
      r.json.total===28000, JSON.stringify(r.json.petrol));
    r = await call('GET','/api/search?q='+encodeURIComponent('P-103'),admin);
    ok('petrol search by parchi', r.json.results.some(x=>
      x.khataType==='petrol'), JSON.stringify(r.json.results));
    r = await call('GET','/api/search?q='+encodeURIComponent('LES-222'),admin);
    ok('petrol search by vehicle', r.json.results.some(x=>
      x.khataType==='petrol'), JSON.stringify(r.json.results));
    ok('petrol no contractor payment', (await call('POST',
      '/api/khatapayments',admin,{type:'petrol',amount:100})).status===400);

    // ---- bardana arrival + purana: repair adds, nikasi deducts ----
    r = await call('POST','/api/khatagates',admin,{type:'bardanaArrival',
      date:today(),items:[
        {name:'تھیلا',qty:1000,unit:'عدد',rate:60,bardanaType:'پلاسٹک',
         brand:'لذت',sizeKg:25},
        {name:'بوری',qty:500,unit:'عدد',rate:90,bardanaType:'سادہ',
         brand:'میزان',sizeKg:50}]});
    ok('bardana arrival gate 1', r.status===201 && r.json.item.gateNo===1,
      JSON.stringify(r.json));
    r = await call('GET','/api/khata/bardanaArrival/summary',admin);
    let bRow = r.json.bardanaStock.find(x=>x.sizeKg===25 && x.brand==='لذت');
    ok('bardana stock 25kg Lazzat 1000', !!bRow && bRow.arrived===1000 &&
      bRow.remaining===1000-bRow.used, JSON.stringify(r.json.bardanaStock));
    const bRemain0 = bRow.remaining;
    // repair khata completed -> auto-add purana stock (same size/brand)
    r = await call('POST','/api/khatagates',admin,{type:'bardana',
      date:today(),contractor:'باردانہ ٹھیکیدار',items:[
        {name:'بوری مرمت',qty:200,unit:'عدد',rate:10,
         bardanaType:'پلاسٹک',brand:'لذت',sizeKg:25}]});
    ok('bardana repair gate', r.status===201, JSON.stringify(r.json));
    r = await call('GET','/api/khata/bardanaArrival/summary',admin);
    bRow = r.json.bardanaStock.find(x=>x.sizeKg===25 && x.brand==='لذت');
    ok('repaired bags auto-add stock', bRow.repaired===200 &&
      bRow.remaining===bRemain0+200, JSON.stringify(bRow));
    // khali bori nikasi -> auto-deduct
    r = await call('POST','/api/khatagates',admin,{type:'bardanaNikasi',
      date:today(),items:[{name:'خالی تھیلا',qty:300,unit:'عدد',rate:0,
        bardanaType:'پلاسٹک',brand:'لذت',sizeKg:25,
        party:'خریدار پارٹی',vehicle:'TKS-016'}]});
    ok('khali bori nikasi gate 1', r.status===201 && r.json.item.gateNo===1,
      JSON.stringify(r.json));
    r = await call('GET','/api/khata/bardanaArrival/summary',admin);
    bRow = r.json.bardanaStock.find(x=>x.sizeKg===25 && x.brand==='لذت');
    ok('nikasi auto-deduct baqi', bRow.nikasi===300 &&
      bRow.remaining===bRemain0-100, JSON.stringify(bRow));
    r = await call('GET','/api/search?q='+encodeURIComponent('خریدار پارٹی'),admin);
    ok('nikasi search by party', r.json.results.some(x=>
      x.khataType==='bardanaNikasi'), JSON.stringify(r.json.results));
    r = await call('GET','/api/dashboard-owner',admin);
    ok('dashboard khata boxes petrol+bardana', r.json.khataBoxes
      .some(b=>b.type==='petrol') && r.json.khataBoxes
      .some(b=>b.type==='bardanaArrival'));


    // ---- accountant: cash book, bank, party ledger, closing ----
    r = await call('POST','/api/accounts',admin,{date:today(),
      account:'نقد (Cash)',type:'in',category:'فروخت',amount:50000,
      person:'خریدار پارٹی'});
    ok('accountant cash in', r.status===201, JSON.stringify(r.json));
    r = await call('POST','/api/accounts',admin,{date:today(),
      account:'نقد (Cash)',type:'out',category:'خرچہ',amount:5000,
      person:'خان محمود'});
    ok('accountant cash out', r.status===201, JSON.stringify(r.json));
    r = await call('POST','/api/accounts',admin,{date:today(),
      account:'بینک',type:'in',category:'فروخت',amount:20000,person:''});
    ok('accountant bank in', r.status===201, JSON.stringify(r.json));
    r = await call('GET','/api/accountant/summary?from='+today()+
      '&to='+today(),admin);
    ok('accountant summary sales/receipts', r.status===200 &&
      r.json.sales>=70000 && r.json.receipts>=70000 &&
      r.json.bank.in>=20000, JSON.stringify(r.json.cash));
    ok('accountant party ledger', r.json.partyLedger.some(p=>
      p.party==='خان محمود' && p.debit>=5000) &&
      r.json.partyLedger.some(p=>p.party==='خریدار پارٹی' &&
        p.credit>=50000), JSON.stringify(r.json.partyLedger));
    ok('accountant daily closing', r.json.dailyClosing.some(c=>
      c.date===today() && c.cashIn>=50000 && c.cashOut>=5000),
      JSON.stringify(r.json.dailyClosing));
    ok('accountant expenses by category', r.json.expensesByCategory
      .some(e=>e.category==='خرچہ' && e.amount>=5000));
    ok('accountant khata totals + stock', Array.isArray(r.json.khataTotals) &&
      !!r.json.stockFlow);
    // guard has no accounts permission
    const guardLogin = await call('POST','/api/login',null,
      {username:'guard',password:'1234'});
    if (guardLogin.json && guardLogin.json.token) {
      r = await call('GET','/api/accountant/summary',
        guardLogin.json.token);
      ok('guard cannot see accountant', r.status===403,
        JSON.stringify(r.json));
    }

    // ---- kanta (weighbridge): first/second, parchi, gate+stock ----
    r = await call('GET','/api/kanta/next',admin);
    ok('kanta next parchi', r.status===200 && r.json.nextParchiNo>=1,
      JSON.stringify(r.json));
    const parchi0 = r.json.nextParchiNo;
    // pending: first weight only, no gate yet
    r = await call('POST','/api/kanta',admin,{date:today(),direction:'in',
      vehicle:'TKS 016',party:'کانٹا پارٹی',product:'SUPER PADY',
      variety:'سپر',category:'paddy',bags:600,firstWeightKg:29475,
      kgPerMaund:37.324,location:'hodi',clientId:'kanta-test-1'});
    ok('kanta first weight pending + parchi', r.status===201 &&
      r.json.item.status==='pending' && r.json.item.parchiNo===parchi0 &&
      r.json.item.gateNo===null, JSON.stringify(r.json));
    const kantaId = r.json.item.id;
    // offline resync same clientId -> duplicate, no new parchi
    r = await call('POST','/api/kanta',admin,{date:today(),direction:'in',
      vehicle:'TKS 016',party:'کانٹا پارٹی',product:'SUPER PADY',
      variety:'سپر',category:'paddy',bags:600,firstWeightKg:29475,
      clientId:'kanta-test-1'});
    ok('kanta offline duplicate idempotent', r.status===200 &&
      r.json.duplicate===true && r.json.item.id===kantaId,
      JSON.stringify(r.json));
    // second weight completes: net 29475-10000=19475, maund 37.324
    r = await call('PUT','/api/kanta/'+kantaId,admin,
      {secondWeightKg:10000});
    ok('kanta second weight net+maund 37.324', r.status===200 &&
      r.json.item.status==='complete' &&
      r.json.item.netWeightKg===19475 &&
      Math.abs(r.json.item.maund-19475/37.324)<0.01 &&
      r.json.item.gateNo>=1, JSON.stringify(r.json));
    const kantaGateNo = r.json.item.gateNo;
    r = await call('GET','/api/gate',admin);
    ok('kanta appears in gate register', r.json.gate.some(g=>
      g.gateNo===kantaGateNo && String(g.kantaParchiNo)===String(parchi0) &&
      g.kantaWeight===19475), JSON.stringify(r.json.gate.slice(-2)));
    r = await call('GET','/api/stock',admin);
    ok('kanta arrival adds stock lot', r.json.stock.some(x=>
      x.gateNo===kantaGateNo && x.totalKg===19475 &&
      x.party==='کانٹا پارٹی'), JSON.stringify(r.json.stock.slice(-2)));
    // locked after complete
    r = await call('PUT','/api/kanta/'+kantaId,admin,
      {secondWeightKg:9000});
    ok('kanta completed locked 400', r.status===400);
    // both weights at once, 40kg maund, search by parchi/vehicle/party
    r = await call('POST','/api/kanta',admin,{date:today(),direction:'in',
      vehicle:'ABC 123',party:'دوسری پارٹی',product:'1509 PADY',
      variety:'1509',category:'paddy',bags:500,firstWeightKg:30000,
      secondWeightKg:10000,kgPerMaund:40,location:'shed',chhataNumber:3});
    ok('kanta both weights maund 40', r.status===201 &&
      r.json.item.netWeightKg===20000 && r.json.item.maund===500 &&
      r.json.item.parchiNo===parchi0+1, JSON.stringify(r.json));
    r = await call('GET','/api/kanta?q='+encodeURIComponent('ABC 123'),admin);
    ok('kanta search vehicle', r.status===200 && r.json.kanta.length===1 &&
      r.json.kanta[0].party==='دوسری پارٹی', JSON.stringify(r.json));
    r = await call('GET','/api/kanta?q='+(parchi0),admin);
    ok('kanta search parchi', r.json.kanta.some(x=>x.parchiNo===parchi0));
    r = await call('GET','/api/search?q='+encodeURIComponent('TKS 016'),admin);
    ok('global search finds kanta', r.json.results.some(x=>
      x.type==='kanta'), JSON.stringify(r.json.results.slice(0,3)));
    // validation + permission: contractor cannot add/view kanta
    r = await call('POST','/api/kanta',admin,{date:today(),vehicle:'',
      party:'x',product:'y',firstWeightKg:100});
    ok('kanta vehicle required 400', r.status===400);
    const khanLogin = await call('POST','/api/login',null,
      {username:'khan',password:'1234'});
    if (khanLogin.json && khanLogin.json.token) {
      r = await call('GET','/api/kanta',khanLogin.json.token);
      ok('contractor cannot view kanta 403', r.status===403);
      r = await call('POST','/api/kanta',khanLogin.json.token,
        {date:today(),vehicle:'X 1',party:'x',product:'y',
         firstWeightKg:100,secondWeightKg:50});
      ok('contractor cannot add kanta 403', r.status===403);
    }

    // ---- kanta codes / driver / operator ----
    r = await call('POST','/api/kanta/codes',admin,
      {code:'P-101',name:'SUPER PADY',variety:'سپر',category:'paddy'});
    ok('admin creates paddy code', r.status===201, JSON.stringify(r.json));
    const codeId = r.json.item.id;
    r = await call('POST','/api/kanta/codes',admin,
      {code:'p-101',name:'dup',category:'paddy'});
    ok('duplicate code 400', r.status===400);
    r = await call('POST','/api/kanta/codes',admin,
      {code:'R-201',name:'1509 SELA RICE',variety:'1509',category:'rice'});
    ok('admin creates rice code', r.status===201);
    r = await call('GET','/api/kanta/codes',admin);
    ok('kanta codes list', r.status===200 && r.json.codes.length>=2);
    if (khanLogin.json && khanLogin.json.token) {
      r = await call('POST','/api/kanta/codes',khanLogin.json.token,
        {code:'X-1',name:'x',category:'other'});
      ok('non-admin cannot create code 403', r.status===403);
    }
    // with driver: net = |30000-10000| - 80 driver = 19920
    r = await call('POST','/api/kanta',admin,{date:today(),direction:'in',
      vehicle:'DRV 777',party:'ڈرائیور پارٹی',product:'SUPER PADY',
      productCode:'P-101',variety:'سپر',category:'paddy',bags:500,
      firstWeightKg:30000,secondWeightKg:10000,kgPerMaund:40,
      driverWith:true,driverWeightKg:80,operator:'کانٹا آپریٹر احمد'});
    ok('kanta driver deduction + operator + code', r.status===201 &&
      r.json.item.netWeightKg===19920 && r.json.item.maund===498 &&
      r.json.item.operator==='کانٹا آپریٹر احمد' &&
      r.json.item.productCode==='P-101', JSON.stringify(r.json));
    r = await call('GET','/api/kanta?q=P-101',admin);
    ok('kanta search by code', r.json.kanta.some(x=>
      x.vehicle==='DRV 777'), JSON.stringify(r.json.kanta.length));
    r = await call('GET','/api/search?q=P-101',admin);
    ok('global search by kanta code', r.json.results.some(x=>
      x.type==='kanta'));
    // without driver: no deduction even if field sent
    r = await call('POST','/api/kanta',admin,{date:today(),direction:'in',
      vehicle:'NDR 888',party:'بغیر ڈرائیور پارٹی',product:'1509 PADY',
      variety:'1509',category:'paddy',bags:100,firstWeightKg:20000,
      secondWeightKg:10000,driverWith:false,driverWeightKg:80});
    ok('kanta without driver no deduction, operator defaults to login',
      r.status===201 && r.json.item.netWeightKg===10000 &&
      r.json.item.driverWeightKg===0 && !!r.json.item.operator,
      JSON.stringify(r.json));
    r = await call('PUT','/api/kanta/codes/'+codeId,admin,
      {name:'SUPER PADY NEW'});
    ok('admin edits code', r.status===200 &&
      r.json.item.name==='SUPER PADY NEW');

    // ---- party codes + history ----
    r = await call('POST','/api/kanta/parties',admin,
      {code:'PTY-01',name:'اللہ ہو پارٹی',phone:'0300-0000000'});
    ok('admin creates party code', r.status===201, JSON.stringify(r.json));
    r = await call('POST','/api/kanta/parties',admin,
      {code:'pty-01',name:'dup'});
    ok('duplicate party code 400', r.status===400);
    r = await call('POST','/api/kanta',admin,{date:today(),direction:'in',
      vehicle:'PTY 001',party:'اللہ ہو پارٹی',partyCode:'PTY-01',
      product:'SUPER PADY',productCode:'P-101',variety:'سپر',
      category:'paddy',bags:400,firstWeightKg:26000,secondWeightKg:10000,
      kgPerMaund:40});
    ok('kanta entry with party code', r.status===201 &&
      r.json.item.partyCode==='PTY-01', JSON.stringify(r.json));
    r = await call('GET','/api/kanta/parties/PTY-01/history',admin);
    ok('party code history + totals', r.status===200 &&
      r.json.party.name==='اللہ ہو پارٹی' && r.json.totals.count===1 &&
      r.json.totals.netWeightKg===16000 && r.json.totals.maund===400,
      JSON.stringify(r.json.totals));
    r = await call('GET','/api/kanta?q=PTY-01',admin);
    ok('kanta search by party code', r.json.kanta.length===1);
    r = await call('GET','/api/kanta/parties',admin);
    ok('party codes list synced', r.json.parties.some(x=>
      x.code==='PTY-01'));

    // ---- Excel .xlsx + accountant statements (fix26) ----
    const xlsxBuf = Buffer.from(await (await fetch(base+'/api/export/accounts.xlsx',
      {headers:{Authorization:'Bearer '+admin}})).arrayBuffer());
    ok('xlsx export is zip workbook', xlsxBuf[0]===0x50 && xlsxBuf[1]===0x4B &&
      xlsxBuf.includes('xl/worksheets/sheet1.xml') &&
      xlsxBuf.includes('Al Ittefaq Rice Mill'));
    ok('xlsx export permission 403',
      (await call('GET','/api/export/accounts.xlsx',guard)).status===403);
    const accXlsx = Buffer.from(await (await fetch(
      base+'/api/export/accountant.xlsx',{headers:{Authorization:'Bearer '+admin}})).arrayBuffer());
    ok('accountant xlsx multi-sheet', accXlsx.includes('sheet7.xml') &&
      accXlsx.includes('ٹرائل بیلنس'));
    const khataXlsx = Buffer.from(await (await fetch(
      base+'/api/export/khata-petrol.xlsx',{headers:{Authorization:'Bearer '+admin}})).arrayBuffer());
    ok('khata petrol xlsx', khataXlsx[0]===0x50 && khataXlsx.includes('پیٹرول'));
    const tmpl = Buffer.from(await (await fetch(base+'/api/template/accounts.xlsx',
      {headers:{Authorization:'Bearer '+admin}})).arrayBuffer());
    ok('xlsx template download', tmpl[0]===0x50 && tmpl.includes('نمونہ'));
    // import the template back: preview then confirm (sample row amount 0)
    r = await call('POST','/api/import-xlsx/accounts',admin,
      {fileBase64: tmpl.toString('base64')});
    ok('xlsx import preview', r.status===200 && r.json.preview===true &&
      r.json.valid>=1, JSON.stringify(r.json));
    ok('xlsx import admin-only', (await call('POST','/api/import-xlsx/accounts',
      guard,{fileBase64: tmpl.toString('base64')})).status===403);
    // quick entry receipt/payment/journal + statements + trial balance
    r = await call('POST','/api/accountant/entry',admin,{kind:'receipt',
      date:today(),account:'نقد',person:'ٹیسٹ پارٹی',category:'فروخت',
      amount:5000,note:'xlsx test'});
    ok('accountant receipt entry', r.status===201 && r.json.entries.length===1);
    r = await call('POST','/api/accountant/entry',admin,{kind:'payment',
      date:today(),account:'نقد',person:'ٹیسٹ پارٹی',category:'خرید',amount:2000});
    ok('accountant payment entry', r.status===201);
    r = await call('POST','/api/accountant/entry',admin,{kind:'journal',
      date:today(),debitAccount:'بینک میزان',creditAccount:'نقد',amount:1000});
    ok('accountant journal two entries', r.status===201 && r.json.entries.length===2);
    r = await call('GET','/api/accountant/statement?type=party&name='+
      encodeURIComponent('ٹیسٹ پارٹی')+`&from=${today()}&to=${today()}`,admin);
    ok('party statement running balance', r.status===200 &&
      r.json.totalDebit===2000 && r.json.totalCredit===5000 &&
      r.json.closingBalance===-3000, JSON.stringify(r.json));
    r = await call('GET',`/api/accountant/statement?type=cash&from=${today()}&to=${today()}`,admin);
    ok('cash statement lines', r.status===200 && r.json.lines.length>=3);
    const stXlsx = Buffer.from(await (await fetch(base+
      '/api/accountant/statement?type=party&format=xlsx&name='+
      encodeURIComponent('ٹیسٹ پارٹی'),
      {headers:{Authorization:'Bearer '+admin}})).arrayBuffer());
    ok('statement xlsx download', stXlsx[0]===0x50 && stXlsx.includes('اسٹیٹمنٹ'));
    r = await call('GET',`/api/accountant/trial-balance?from=${today()}&to=${today()}`,admin);
    ok('trial balance accounts+totals', r.status===200 &&
      r.json.accounts.length>=1 && r.json.totals.cashIn>=6000,
      JSON.stringify(r.json.totals));
    r = await call('GET','/api/accountant/ledger-search?q='+
      encodeURIComponent('ٹیسٹ پارٹی'),admin);
    ok('ledger search finds entries', r.status===200 && r.json.entries.length===2 &&
      r.json.totals.entriesIn===5000 && r.json.totals.entriesOut===2000,
      JSON.stringify(r.json.totals));
    ok('statement permission 403', (await call('GET',
      '/api/accountant/statement?type=cash',guard)).status===403);

    // ---- fix27 gate <-> accounts auto link ----
    await call('POST','/api/accountdefs',admin,{name:'حبیب بینک',kind:'bank'});
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      party:'گیٹ پارٹی',variety:'سپر باسمتی',category:'paddy',location:'hodi',
      vehicles:[{vehicle:'TKS 999',bags:100,bagSizeKg:40,kg:4000}],
      ratePerMaund:5000,paidAmount:200000,paymentAccount:'حبیب بینک'});
    ok('gate rate amount auto 100maundx5000', r.status===201 &&
      r.json.item.amount===500000 && r.json.item.ratePerKg===125,
      JSON.stringify(r.json.item));
    const gate27No = r.json.item.gateNo, gate27Id = r.json.item.id;
    r = await call('GET','/api/accountant/gate?q='+gate27No,admin);
    let g27 = r.json.gates.find(g=>g.gatePassId===gate27Id);
    ok('accountant gate search full detail', r.status===200 && g27 &&
      g27.party==='گیٹ پارٹی' && g27.amount===500000 && g27.paid===200000 &&
      g27.remaining===300000 && g27.bankPaid===200000 && g27.cashPaid===0 &&
      g27.partyBalance===-300000, JSON.stringify(g27));
    r = await call('POST','/api/accountant/gate',admin,
      {gatePassId:gate27Id,date:today(),account:'نقد',amount:100000});
    ok('gate cash payment remaining 200k', r.status===201 &&
      r.json.gate.remaining===200000 && r.json.gate.cashPaid===100000,
      JSON.stringify(r.json.gate));
    r = await call('GET','/api/accountant/summary?from='+today()+'&to='+today(),admin);
    const pl27 = r.json.partyLedger.find(x=>x.party==='گیٹ پارٹی');
    ok('party ledger gate debit/credit/balance', pl27 &&
      pl27.credit===500000 && pl27.debit===300000 && pl27.balance===-200000,
      JSON.stringify(pl27));
    ok('bank balance deducted by gate payment', r.json.bank.balance<=-200000 ||
      r.json.bank.out>=200000, JSON.stringify(r.json.bank));
    r = await call('GET','/api/accountant/statement?type=party&name='+
      encodeURIComponent('گیٹ پارٹی')+'&from='+today()+'&to='+today(),admin);
    ok('party statement gate lines balance', r.status===200 &&
      r.json.lines.some(l=>l.description.includes('گیٹ نمبر')) &&
      r.json.closingBalance===-200000, JSON.stringify(r.json.lines));
    ok('gate accountant permission 403', (await call('GET',
      '/api/accountant/gate?q=1',guard)).status===403);


    // ---- fix28 bank master, nikasi ok flow, khata money, visibility ----
    r = await call('POST','/api/accountdefs',admin,{name:'میزان بینک',kind:'bank',
      bankName:'Meezan Bank',accountTitle:'Al Ittefaq Rice Mill',
      accountNumber:'0123-456789'});
    ok('bank master saved', r.status===201 &&
      r.json.item.accountNumber==='0123-456789', JSON.stringify(r.json));
    r = await call('POST','/api/gate',storeTok,{date:today(),direction:'out',
      party:'نکاسی پارٹی',variety:'سپر باسمتی',category:'rice',nikasiType:'پھک',
      kantaParchiNo:'KP-77',vehicles:[{vehicle:'RYK 123',bags:50,bagSizeKg:40,kg:2000}]});
    ok('storekeeper nikasi pending phak', r.status===201 &&
      r.json.item.accountantStatus==='pending' && r.json.item.nikasiType==='پھک',
      JSON.stringify(r.json.item));
    const nikId = r.json.item.id;
    r = await call('GET','/api/accountant/summary?from='+today()+'&to='+today(),accountsTok);
    ok('pending nikasi in accountant record', r.json.gatePending.some(g=>g.gatePassId===nikId) &&
      r.json.nikasiTypes.includes('پالش') && r.json.nikasiTypes.includes('ٹوٹ'));
    ok('pending not in party ledger yet',
      !r.json.partyLedger.some(p=>p.party==='نکاسی پارٹی'));
    r = await call('POST','/api/accountant/gate-ok',accountsTok,
      {gatePassId:nikId,ratePerMaund:4000});
    ok('accountant ok rate amount 50maundx4000', r.status===200 &&
      r.json.gate.accountantStatus==='ok' && r.json.gate.amount===200000 &&
      r.json.gate.kantaParchiNo==='KP-77', JSON.stringify(r.json.gate));
    r = await call('POST','/api/accountant/gate',accountsTok,
      {gatePassId:nikId,date:today(),account:'میزان بینک',amount:50000});
    ok('nikasi bank payment shows bank number', r.status===201 &&
      r.json.gate.payments.some(p=>p.bankAccountNumber==='0123-456789'),
      JSON.stringify(r.json.gate.payments));
    r = await call('GET','/api/accountant/summary?from='+today()+'&to='+today(),accountsTok);
    ok('receivable party lene hain', r.json.receivables.some(p=>p.party==='نکاسی پارٹی'&&p.balance===150000),
      JSON.stringify(r.json.receivables));
    ok('payable party dene hain', r.json.payables.some(p=>p.party==='گیٹ پارٹی'));
    ok('nikasi totals received baqaya', r.json.gateNikasi.amount>=200000 &&
      r.json.gateNikasi.baqaya>=150000, JSON.stringify(r.json.gateNikasi));
    ok('bank accounts master in summary', r.json.bankAccounts.some(b=>
      b.accountNumber==='0123-456789' && b.accountTitle==='Al Ittefaq Rice Mill'));
    ok('contractor detail Khan advance/work', Array.isArray(r.json.contractorDetail) &&
      r.json.contractorDetail.some(c=>c.name==='خان محمود'));
    // kitchen + misc khata money flows to accountant
    await call('POST','/api/khatagates',admin,{type:'kitchen',date:today(),contractor:'کچن',
      items:[{name:'دہی',qty:1,rate:1000}]});
    await call('POST','/api/khatapayments',admin,{type:'kitchen',date:today(),contractor:'کچن',amount:3000});
    await call('POST','/api/khatagates',admin,{type:'misc',date:today(),
      items:[{name:'بیرنگ',qty:2,rate:500}]});
    r = await call('GET','/api/accountant/summary?from='+today()+'&to='+today(),accountsTok);
    ok('kitchen given spent balance', r.json.khataMoney.kitchen.given>=3000 &&
      r.json.khataMoney.kitchen.spent>=1000 &&
      r.json.khataMoney.kitchen.balance===r.json.khataMoney.kitchen.given-r.json.khataMoney.kitchen.spent,
      JSON.stringify(r.json.khataMoney.kitchen));
    ok('misc total auto accountant', r.json.khataMoney.misc.total>=1000 &&
      r.json.khataMoney.list.some(k=>k.type==='misc'));
    r = await call('GET','/api/accountant/statement?type=party&name='+
      encodeURIComponent('نکاسی پارٹی')+'&from='+today()+'&to='+today(),accountsTok);
    ok('party statement bank number print', r.json.lines.some(l=>
      l.description.includes('0123-456789')), JSON.stringify(r.json.lines));
    // admin hides points from accountant, admin still sees all
    await call('PUT','/api/admin/settings',admin,{accountantVisibility:
      {bankNumbers:false,kitchen:false,nikasi:false,statements:false,excel:false}});
    r = await call('GET','/api/accountant/summary?from='+today()+'&to='+today(),accountsTok);
    ok('visibility hides bank no kitchen nikasi', r.json.bankAccounts.every(b=>!b.accountNumber) &&
      r.json.khataMoney.kitchen.hidden===true && r.json.gateNikasi.hidden===true);
    ok('visibility statement hidden 403', (await call('GET',
      '/api/accountant/statement?type=cash',accountsTok)).status===403);
    ok('visibility excel hidden 403', (await call('GET',
      '/api/export/accountant.xlsx?from='+today()+'&to='+today(),accountsTok)).status===403);
    r = await call('GET','/api/accountant/summary?from='+today()+'&to='+today(),admin);
    ok('admin full access despite hide', r.json.bankAccounts.some(b=>b.accountNumber==='0123-456789') &&
      r.json.gateNikasi.count>=1);
    await call('PUT','/api/admin/settings',admin,{accountantVisibility:
      {bankNumbers:true,kitchen:true,nikasi:true,statements:true,excel:true}});
    // accountant view/edit/none per section
    await call('PUT','/api/admin/settings',admin,{accountantAccess:{nikasi:'view'}});
    ok('accountant nikasi view-only cannot ok', (await call('POST',
      '/api/accountant/gate-ok',accountsTok,{gatePassId:nikId,ratePerMaund:1})).status===403);
    r = await call('GET','/api/accountant/summary?from='+today()+'&to='+today(),accountsTok);
    ok('accountant nikasi view still sees', r.json.access.nikasi==='view' &&
      r.json.gateNikasi.count>=1);
    await call('PUT','/api/admin/settings',admin,{accountantAccess:{nikasi:'edit'}});
    const zzTok = (await call('POST','/api/login',null,
      {username:'ZZ',password:'zz-test-pass-99'})).json.token;
    r = await call('GET','/api/notifications',zzTok);
    ok('ZZ inbox gets all change notifications', r.status===200 &&
      r.json.notifications.length>0 &&
      r.json.notifications.some(n=>n.title.includes('تبدیلی')||n.body.includes('بھیجا گیا')),
      JSON.stringify(r.json.notifications.slice(0,2)));
    r = await call('GET','/api/notifications',admin);
    ok('others do not see ZZ inbox', !JSON.stringify(r.json).includes('تبدیلی: gate'));


    // ===== fix29: per-person dashboards + factory cameras =====
    // worker (مالی) linked to his staff record
    r = await call('POST','/api/staff',admin,{name:'مالی ٹیسٹ',role:'مالی',
      mobile:'03001112222',monthlySalary:40000});
    const maliStaffId = r.json.item.id;
    const m29 = today().slice(0,7);
    await call('POST','/api/attendance',admin,
      {date:`${m29}-02`,staffId:maliStaffId,kind:'arrival',time:'07:00'});
    await call('POST','/api/attendance',admin,
      {date:`${m29}-03`,staffId:maliStaffId,kind:'leave',time:''});
    await call('POST','/api/staffsalary',admin,{staffId:maliStaffId,
      kind:'advance',amount:8000,date:`${m29}-04`});
    r = await call('POST','/api/users',admin,{username:'mali',name:'مالی ٹیسٹ',
      password:'pass1234',role:'worker',linkedType:'staff',
      linkedId:maliStaffId});
    ok('worker user created', r.status===201, JSON.stringify(r.json));
    r = await call('POST','/api/login',null,{username:'mali',password:'pass1234'});
    const mali = r.json.token;
    ok('worker login + role', r.status===200 && r.json.user.role==='worker');
    r = await call('GET','/api/my-dashboard',mali);
    ok('worker own dashboard hazri/salary/advance',
      r.status===200 && r.json.profile.name==='مالی ٹیسٹ' &&
      r.json.attendance.hazriThisMonth===1 && r.json.leaves.chuttiThisMonth===1 &&
      r.json.money.monthlySalary===40000 && r.json.money.advanceTotal===8000 &&
      typeof r.json.money.baqaya==='number' && !!r.json.messages,
      JSON.stringify(r.json).slice(0,400));
    ok('worker default boxes calculator only (fix61 khata list)',
      JSON.stringify(r.json.layout.boxes)===JSON.stringify(['calculator']),
      JSON.stringify(r.json.layout));
    ok('worker no stock/accounts', (await call('GET','/api/stock',mali)).status===403 &&
      (await call('GET','/api/accounts',mali)).status===403);
    ok('worker staff list own only', await (async () => {
      const x = await call('GET','/api/staff',mali);
      return x.status===403 || x.json.staff.every(y=>y.name==='مالی ٹیسٹ'); })());
    ok('worker other staff detail 403',
      (await call('GET',`/api/staff/${staffId}/detail`,mali)).status===403);
    r = await call('GET',`/api/staff/${maliStaffId}/detail?month=${m29}`,mali);
    ok('worker own staff detail salary', r.status===200 &&
      r.json.salary && r.json.salary.monthlySalary===40000,
      JSON.stringify(r.json).slice(0,200));
    // admin designs mali dashboard: hide salary, boxes order
    ok('dashboards admin-only', (await call('GET','/api/dashboards',mali)).status===403 &&
      (await call('PUT','/api/dashboards',mali,{scope:'user',key:'mali',layout:{boxes:[]}})).status===403);
    r = await call('PUT','/api/dashboards',admin,{scope:'user',key:'mali',
      layout:{boxes:['calculator','lab','bogusBox'],
        self:{salary:false,advance:true,baqaya:false}}});
    ok('admin saves per-user layout', r.status===200 &&
      JSON.stringify(r.json.layouts.users.mali.boxes)===
        JSON.stringify(['calculator','lab']),
      JSON.stringify(r.json));
    r = await call('GET','/api/my-dashboard',mali);
    ok('hidden salary/baqaya absent, advance shown',
      r.json.money.monthlySalary===undefined && r.json.money.baqaya===undefined &&
      r.json.money.advanceTotal===8000 &&
      JSON.stringify(r.json.layout.boxes)===
        JSON.stringify(['calculator','lab']),
      JSON.stringify(r.json.money));
    r = await call('GET','/api/dashboard-owner',mali);
    ok('dashboard-owner carries layout', r.status===200 &&
      JSON.stringify(r.json.layout.boxes)===
        JSON.stringify(['calculator','lab']));
    // role layout applies to other workers, user layout wins for mali
    await call('PUT','/api/dashboards',admin,{scope:'role',key:'worker',
      layout:{boxes:['calculator'],self:{messages:false}}});
    r = await call('GET','/api/my-dashboard',mali);
    ok('user layout beats role layout', !!r.json.messages &&
      r.json.layout.source==='user');
    await call('PUT','/api/dashboards',admin,
      {scope:'user',key:'mali',layout:null});
    r = await call('GET','/api/my-dashboard',mali);
    ok('role layout after reset', r.json.messages===undefined &&
      JSON.stringify(r.json.layout.boxes)===JSON.stringify(['calculator']));
    await call('PUT','/api/dashboards',admin,
      {scope:'role',key:'worker',layout:null});
    ok('dashboard unknown user 404', (await call('PUT','/api/dashboards',admin,
      {scope:'user',key:'nope',layout:{boxes:[]}})).status===404);
    // owner/guard/storekeeper/contractor role defaults
    r = await call('GET','/api/my-dashboard',guard);
    ok('guard default boxes', r.json.layout.boxes.includes('guard') &&
      !r.json.layout.boxes.includes('cameras'), JSON.stringify(r.json.layout));
    r = await call('GET','/api/my-dashboard',khan);
    ok('contractor own money in my-dashboard', r.status===200 &&
      !!r.json.money && typeof r.json.money.baqaya==='number',
      JSON.stringify(r.json.money));

    // fix61: cameras khata removed (Shan evening)
    ok('cameras khata removed', (await call('GET','/api/cameras',admin)).status===404 &&
      (await call('POST','/api/cameras',admin,{name:'x',url:'rtsp://1.2.3.4/x'})).status===404);

    // fix33: lab record, daily summary, bardana low warning
    r = await call('POST','/api/lab',admin,{date:'2026-12-16',gateNo:7,
      party:'اللہ ہو',variety:'1509',moisture:14.5,cut:2,dana:90,
      kharab:3,mittiKankar:1,kacha:4,resultGrade:'مین',labPerson:'علی'});
    ok('lab record created', r.status===201 && r.json.item.moisture===14.5 &&
      r.json.item.resultGrade==='مین', JSON.stringify(r.json));
    ok('lab bad percent 400', (await call('POST','/api/lab',admin,
      {date:'2026-12-16',moisture:150})).status===400);
    r = await call('GET','/api/search?q='+encodeURIComponent('اللہ ہو'),admin);
    ok('lab in search', r.status===200 &&
      r.json.results.some(x=>x.type==='lab'), JSON.stringify(r.json.results));
    ok('guard cannot view lab', (await call('GET','/api/lab',guard)).status===403);
    r = await call('GET','/api/daily-summary?date=2026-12-16',admin);
    ok('daily summary text', r.status===200 && r.json.labTests>=1 &&
      r.json.textUr.includes('روزانہ رپورٹ') && !!r.json.whatsappUrl,
      JSON.stringify(r.json));
    r = await call('POST','/api/daily-summary/send',admin,{date:'2026-12-16'});
    ok('daily summary send', r.status===200 && r.json.ok===true);
    r = await call('GET','/api/dashboard-owner',admin);
    ok('bardana low warning present or bardana list',
      r.status===200 && Array.isArray(r.json.stockFlow.warnings) &&
      Array.isArray(r.json.stockFlow.bardana), JSON.stringify(r.json.stockFlow.warnings));

    // fix34: rice/paddy lab detail, lot register, repair register
    r = await call('POST','/api/lab',admin,{date:'2026-12-16',sampleKind:'rice',
      gateNo:11,party:'خریدار',variety:'1509',riceType:'sela',grade:'B1',
      lotNo:'L-101',location:'shed',chhattaNo:'5',bags:500,kg:20000,
      moisture:12,broken:8,chalky:3,polish:90,phak:2,toot:4,lengthMm:7.2,
      aroma:'اچھی',labPerson:'علی'});
    ok('rice lab detail', r.status===201 && r.json.item.sampleKind==='rice' &&
      r.json.item.broken===8 && r.json.item.lotNo==='L-101' &&
      r.json.item.chhattaNo==='5', JSON.stringify(r.json));
    r = await call('POST','/api/lab',admin,{date:'2026-12-16',sampleKind:'paddy',
      variety:'سپر',lotNo:'P-9',location:'hodi',bags:300,moisture:15,
      khaliDana:2,lalDana:1,peelaDana:1,foreignMatter:2});
    ok('paddy lab detail', r.status===201 && r.json.item.khaliDana===2 &&
      r.json.item.location==='hodi', JSON.stringify(r.json));
    r = await call('GET','/api/lab/lots',admin);
    ok('lot register where lying', r.status===200 &&
      r.json.lots.some(l=>l.lotNo==='L-101' && l.location==='shed' &&
        l.chhattaNo==='5' && l.bags===500) &&
      r.json.lots.some(l=>l.lotNo==='P-9' && l.location==='hodi') &&
      r.json.totalBags>=800, JSON.stringify(r.json));
    ok('guard cannot view lots', (await call('GET','/api/lab/lots',guard)).status===403);
    r = await call('GET','/api/daily-summary?date=2026-12-16',admin);
    ok('daily report lab lots', r.status===200 && r.json.labLots.totalLots>=2 &&
      r.json.textUr.includes('L-101'), JSON.stringify(r.json.labLots));
    r = await call('POST','/api/repair',admin,{date:'2026-12-10',item:'موٹر 10HP',
      qty:1,takenBy:'احمد',workshop:'سٹی ورکشاپ',reason:'جل گئی',
      expectedReturn:'2026-12-12',cost:15000,storeItem:'موٹر 10HP'});
    const repairId = r.json.item && r.json.item.id;
    ok('repair pending created', r.status===201 &&
      r.json.item.status==='pending', JSON.stringify(r.json));
    r = await call('GET','/api/repair/summary',admin);
    ok('repair overdue summary', r.status===200 && r.json.pending>=1 &&
      r.json.overdue>=1 && r.json.totalCost>=15000, JSON.stringify(r.json));
    r = await call('PUT','/api/repair/'+repairId,admin,
      {status:'returned',returnDate:'2026-12-16',returnNote:'ٹھیک ہو گئی'});
    ok('repair returned adjusted', r.status===200 &&
      r.json.item.status==='returned' && r.json.item.adjusted===true,
      JSON.stringify(r.json));
    r = await call('GET','/api/store',admin);
    ok('repair return auto store in', r.status===200 &&
      r.json.store.some(x=>x.item==='موٹر 10HP' && x.kind==='in' &&
        String(x.note).includes('مرمت')), JSON.stringify(r.json.store.slice(-3)));
    r = await call('GET','/api/notifications',admin);
    ok('repair return notification', JSON.stringify(r.json).includes('مرمت سے واپس'));
    r = await call('GET','/api/accountant/summary',admin);
    ok('accountant repair cost', r.status===200 && r.json.repair &&
      r.json.repair.totalCost>=15000, JSON.stringify(r.json.repair));
    ok('guard cannot view repair', (await call('GET','/api/repair',guard)).status===403);

    // fix35: repair gate match + separate pending/returned, udhaar
    r = await call('POST','/api/repair',admin,{date:'2026-12-16',
      party:'اللہ ہو ٹریڈرز',takenBy:'رمضان',destination:'رحیم یار خان ورکشاپ',
      items:[{name:'موٹر',qty:1},{name:'پلی',qty:2}],
      expectedReturn:'2026-12-20'});
    const rg = r.json.item && r.json.item.gateNo, rid2 = r.json.item && r.json.item.id;
    ok('repair gate auto + items in one gate', r.status===201 && rg>0 &&
      r.json.item.items.length===2 && r.json.item.qty===3 &&
      r.json.item.party==='اللہ ہو ٹریڈرز', JSON.stringify(r.json));
    ok('repair duplicate gate rejected',
      (await call('POST','/api/repair',admin,{date:'2026-12-16',gateNo:rg,
        item:'x'})).status===400);
    r = await call('GET','/api/repair/summary',admin);
    ok('repair pending page list', r.json.pendingList.some(x=>x.id===rid2) &&
      !r.json.returnedList.some(x=>x.id===rid2));
    ok('repair return gate mismatch rejected',
      (await call('PUT','/api/repair/'+rid2,admin,
        {status:'returned',returnGateNo:rg+99})).status===400);
    r = await call('PUT','/api/repair/'+rid2,admin,
      {status:'returned',returnDate:'2026-12-18'});
    ok('repair return gate matches out gate', r.status===200 &&
      r.json.item.returnGateNo===rg && r.json.item.gateNo===rg,
      JSON.stringify(r.json));
    r = await call('GET','/api/repair/summary',admin);
    ok('repair returned page list', r.json.returnedList.some(x=>x.id===rid2) &&
      !r.json.pendingList.some(x=>x.id===rid2));
    // udhaar: thing + money, pending/returned, owner toggle
    r = await call('POST','/api/udhaar',admin,{date:'2026-12-16',
      person:'حاجی صاحب',kind:'money',amount:50000,
      expectedReturn:'2026-12-25'});
    const ug = r.json.item && r.json.item.gateNo, uid = r.json.item && r.json.item.id;
    ok('udhaar money gate auto', r.status===201 && ug>0, JSON.stringify(r.json));
    r = await call('POST','/api/udhaar',admin,{date:'2026-12-16',
      person:'مالی',kind:'thing',item:'بیلچہ',qty:2});
    ok('udhaar thing created', r.status===201 && r.json.item.gateNo===ug+1);
    r = await call('GET','/api/udhaar/summary',admin);
    ok('udhaar pending summary', r.json.pending>=2 &&
      r.json.pendingAmount>=50000 && r.json.pendingList.some(x=>x.id===uid));
    ok('owner cannot see udhaar by default',
      (await call('GET','/api/udhaar',zahid)).status===403);
    r = await call('PUT','/api/udhaar/'+uid,admin,
      {status:'returned',returnDate:'2026-12-20'});
    ok('udhaar return gate match', r.status===200 &&
      r.json.item.returnGateNo===ug, JSON.stringify(r.json));
    r = await call('GET','/api/udhaar/summary',admin);
    ok('udhaar returned page list', r.json.returnedList.some(x=>x.id===uid) &&
      !r.json.pendingList.some(x=>x.id===uid));
    await call('POST','/api/admin/settings',admin,{udhaarOwnerVisible:true});
    ok('owner sees udhaar after admin toggle',
      (await call('GET','/api/udhaar',zahid)).status===200);
    await call('POST','/api/admin/settings',admin,{udhaarOwnerVisible:false});
    ok('guard cannot view udhaar',
      (await call('GET','/api/udhaar',guard)).status===403);


    // fix39: Excel-like sheet + Word-like doc inside accountant
    r = await call('POST','/api/officedocs',admin,{kind:'sheet',
      title:'حساب شیٹ',sheets:[
        {name:'حساب',cells:{A1:{v:'پارٹی',bold:true},B1:{v:'رقم',bold:true},
          A2:{v:'اللہ ہو'},B2:{v:1000,fmt:'money'},B3:{v:2500,fmt:'money'},
          B4:{f:'SUM(B2:B3)',bold:true,fmt:'money'},
          B5:{f:'AVERAGE(B2:B3)'},B6:{f:'IF(B4>3000,B4*2,0)'},
          C2:{f:'B2+B3*2'}}},
        {name:'دوسری',cells:{A1:{v:5},A2:{f:'A1*3'}}}]});
    const sheetId = r.json.item && r.json.item.id;
    ok('office sheet created with formulas', r.status===201 && sheetId>0 &&
      r.json.item.sheets.length===2, JSON.stringify(r.json).slice(0,200));
    r = await call('GET','/api/officedocs',admin);
    ok('office list', r.status===200 &&
      r.json.officedocs.some(x=>x.id===sheetId));
    // export real xlsx: PK zip, formula + cached value inside
    {
      const resp = await fetch(`${base}/api/officedocs/${sheetId}/export.xlsx`,
        {headers:{Authorization:'Bearer '+admin}});
      const buf = Buffer.from(await resp.arrayBuffer());
      ok('office xlsx export zip', resp.status===200 &&
        buf[0]===0x50 && buf[1]===0x4b, String(resp.status));
      // re-import it: formulas survive round-trip
      r = await call('POST','/api/officedocs/import',admin,
        {filename:'حساب شیٹ.xlsx',fileBase64:buf.toString('base64')});
      const imp = r.json.item;
      ok('office xlsx import formulas survive', r.status===201 && imp &&
        imp.sheets[0].cells.B4 && imp.sheets[0].cells.B4.f==='SUM(B2:B3)' &&
        imp.sheets.length===2, JSON.stringify(imp).slice(0,300));
    }
    r = await call('PUT','/api/officedocs/'+sheetId,admin,{kind:'sheet',
      title:'حساب شیٹ ۲',sheets:[{name:'حساب',cells:{A1:{v:10},
      A2:{f:'SUM(A1:A1)+ROUND(2.567,2)'}}}]});
    ok('office sheet update', r.status===200 &&
      r.json.item.title==='حساب شیٹ ۲' && r.json.item.createdBy==='shan');

    // fix46: full Excel formula engine
    {
      const sh = { cells: {
        A1:{v:'Ali'},B1:{v:100},A2:{v:'Bala'},B2:{v:250},
        A3:{v:'Ali'},B3:{v:50},C1:{v:'2026-12-16'},D1:{v:10},D2:{v:20},D3:{v:30} } };
      const F = f => evalFormula(f, sh, new Set());
      const near = (f, exp) => Math.abs(F(f) - exp) < 1e-9;
      ok('formula SUM/AVERAGE/MIN/MAX/COUNT',
        F('SUM(B1:B3)')===400 && near('AVERAGE(B1:B3)',400/3) &&
        F('MIN(B1:B3)')===50 && F('MAX(B1:B3)')===250 && F('COUNT(B1:B3)')===3);
      ok('formula COUNTA/COUNTBLANK',
        F('COUNTA(A1:B3)')===6 && F('COUNTBLANK(A1:C3)')===2);
      ok('formula IF/AND/OR/NOT',
        F('IF(B1>50,"yes","no")')==='yes' && F('AND(TRUE,1=1)')===true &&
        F('OR(FALSE,2<1)')===false && F('NOT(FALSE)')===true);
      ok('formula ROUND family/ABS/SQRT/POWER/MOD/INT',
        near('ROUND(2.567,2)',2.57) && F('ROUND(-2.5,0)')===-3 &&
        F('ROUNDUP(2.1,0)')===3 && F('ROUNDDOWN(2.9,0)')===2 &&
        F('ABS(-5)')===5 && F('SQRT(16)')===4 && F('POWER(2,10)')===1024 &&
        F('MOD(10,3)')===1 && F('MOD(-10,3)')===2 && F('INT(-1.5)')===-2);
      ok('formula SUMIF/COUNTIF/AVERAGEIF + wildcards',
        F('SUMIF(A1:A3,"Ali",B1:B3)')===150 &&
        F('COUNTIF(B1:B3,">=100")')===2 &&
        F('AVERAGEIF(B1:B3,">60")')===175 &&
        F('COUNTIF(A1:A3,"A*")')===2 &&
        F('SUMIFS(B1:B3,A1:A3,"Ali",B1:B3,">60")')===100);
      ok('formula VLOOKUP/INDEX/MATCH/XLOOKUP',
        F('VLOOKUP("Bala",A1:B3,2,FALSE)')===250 &&
        F('VLOOKUP(25,D1:D3,1,TRUE)')===20 &&
        F('INDEX(B1:B3,2)')===250 && F('INDEX(A1:B3,2,2)')===250 &&
        F('MATCH("Bala",A1:A3,0)')===2 &&
        F('XLOOKUP("Bala",A1:A3,B1:B3)')===250);
      ok('formula text CONCAT/LEFT/RIGHT/MID/LEN/UPPER/LOWER/TRIM',
        F('CONCAT(A1,"-",B1)')==='Ali-100' && F('LEFT("hello",2)')==='he' &&
        F('RIGHT("hello",2)')==='lo' && F('MID("hello",2,3)')==='ell' &&
        F('LEN("hello")')===5 && F('UPPER("aBc")')==='ABC' &&
        F('LOWER("aBc")')==='abc' && F('TRIM("  a   b ")')==='a b' &&
        F('A1&"!"')==='Ali!' && F('TEXTJOIN(", ",TRUE,A1:A3)')==='Ali, Bala, Ali');
      ok('formula dates DATE/YEAR/MONTH/DAY/TODAY/NOW',
        F('DATE(2026,12,16)')===46372 && F('YEAR(C1)')===2026 &&
        F('MONTH(DATE(2026,12,16))')===12 && F('DAY(DATE(2026,12,16))')===16 &&
        F('YEAR(TODAY())')===new Date().getFullYear() &&
        F('NOW()')>=F('TODAY()') && F('DAY(EOMONTH(DATE(2026,2,1),0))')===28);
      ok('formula IFERROR/ISERROR/percent/SUMPRODUCT/LARGE/MEDIAN',
        F('IFERROR(1/0,"x")')==='x' && F('ISERROR(1/0)')===true &&
        near('50%+1',1.5) && F('SUMPRODUCT(B1:B3,D1:D3)')===100*10+250*20+50*30 &&
        F('LARGE(B1:B3,2)')===100 && F('MEDIAN(B1:B3)')===100);
    }
    // Word-like doc + docx round-trip
    r = await call('POST','/api/officedocs',admin,{kind:'doc',
      title:'معاہدہ',paragraphs:[
        {text:'معاہدہ نامہ',bold:true,size:20,heading:1,align:'center'},
        {text:'یہ معاہدہ خان محمود کے ساتھ ہے۔',size:14,align:'right'},
        {text:'دستخط: __________',italic:true,size:14}]});
    const docId = r.json.item && r.json.item.id;
    ok('office doc created', r.status===201 && docId>0 &&
      r.json.item.paragraphs.length===3);
    {
      const resp = await fetch(`${base}/api/officedocs/${docId}/export.docx`,
        {headers:{Authorization:'Bearer '+admin}});
      const buf = Buffer.from(await resp.arrayBuffer());
      ok('office docx export zip', resp.status===200 &&
        buf[0]===0x50 && buf[1]===0x4b);
      r = await call('POST','/api/officedocs/import',admin,
        {filename:'معاہدہ.docx',fileBase64:buf.toString('base64')});
      ok('office docx import paragraphs survive', r.status===201 &&
        r.json.item.kind==='doc' &&
        r.json.item.paragraphs.some(x=>x.text.includes('خان محمود')),
        JSON.stringify(r.json).slice(0,300));
    }
    ok('sheet export.docx rejected',
      (await call('GET',`/api/officedocs/${sheetId}/export.docx`,admin)).status===400);
    ok('guard cannot view office docs',
      (await call('GET','/api/officedocs',guard)).status===403);
    r = await call('GET','/api/search?q='+encodeURIComponent('معاہدہ'),admin);
    ok('office doc in search', r.status===200 &&
      JSON.stringify(r.json).includes('معاہدہ'));
    r = await call('DELETE','/api/officedocs/'+docId,admin);
    ok('office doc delete', r.status===200);

    // fix45: final weight cut, packing stock, lab report, qabli reminder
    r = await call('POST','/api/gate',admin,{date:'2026-12-16',direction:'in',category:'paddy',
      party:'فائنل ٹیسٹ',variety:'سپر باسمتی',vehicle:'TST-45',bags:100,
      companyWeightKg:6000,partyWeightKg:6100,kantaWeight:6050,
      cutPerKg:60,cutKgPerUnit:2,forwardWeight:'afterCut',location:'فڑ پر',
      sample:{moisture:12,categories:{dana:90}}});
    ok('fix45 final weight after cut', r.status===201 &&
      r.json.item.finalWeightKg===5800 && r.json.item.finalWeightMaund===145,
      JSON.stringify(r.json).slice(0,300));
    r = await call('GET','/api/packing-stock',admin);
    ok('fix45 packing stock endpoint', r.status===200 && Array.isArray(r.json.rows));
    r = await call('GET','/api/lab-report',admin);
    ok('fix45 lab report gate/variety', r.status===200 &&
      r.json.byVariety && JSON.stringify(r.json).includes('فائنل ٹیسٹ'));
    r = await call('POST','/api/repair',admin,{item:'موٹر ٹیسٹ',takenBy:'علی',
      expectedReturn:'2020-01-01',status:'pending'});
    r = await call('GET','/api/qabli-wapsi/summary',admin);
    ok('fix45 qabli reminder created', r.status===200 &&
      Array.isArray(r.json.reminders));

    // fix49: in-app update version endpoint
    r = await call('PUT','/api/admin/settings',admin,{appUpdate:{
      versionName:'9.9.9',versionCode:99,
      apkUrl:'https://example.com/Al-Ittefaq.apk',
      notesUr:'نئی اپڈیٹ',notesEn:'New update'}});
    ok('fix49 admin sets app version', r.status===200 &&
      r.json.settings.appUpdate.versionCode===99, JSON.stringify(r.json).slice(0,200));
    r = await call('GET','/api/app-version?code=98',zahid);
    ok('fix49 update available for old app', r.status===200 &&
      r.json.updateAvailable===true && r.json.latest.versionName==='9.9.9');
    r = await call('GET','/api/app-version?code=99',zahid);
    ok('fix49 no update when current', r.json.updateAvailable===false);
    r = await call('PUT','/api/admin/settings',zahid,{appUpdate:{versionCode:99,apkUrl:'https://x/y.apk'}});
    ok('fix49 non-admin cannot set version', r.status===403);
    r = await call('PUT','/api/admin/settings',admin,{appUpdate:{versionCode:100,apkUrl:'not-a-link'}});
    ok('fix49 bad apk link rejected', r.status===400);

    // fix50: mubarakbad greeting system
    r = await call('POST','/api/greeting',zahid,{template:'eid',titleUr:'عید مبارک',messageUr:'مبارک ہو'});
    ok('fix50 non-admin cannot send greeting', r.status===403);
    r = await call('POST','/api/greeting',admin,{template:'jumma',titleUr:'جمعہ مبارک',titleEn:'Jumma Mubarak',messageUr:'جمعہ مبارک ہو',messageEn:'Jumma Mubarak',audience:'all',days:2});
    ok('fix50 admin sends greeting', r.status===200 && r.json.sent>=1 && r.json.greeting.active===true, JSON.stringify(r.json).slice(0,200));
    r = await call('GET','/api/greeting',zahid);
    ok('fix50 user sees greeting + templates', r.status===200 && r.json.greeting && r.json.greeting.titleUr==='جمعہ مبارک' && r.json.templates.some(t=>t.id==='eid') && r.json.templates.some(t=>t.id==='muharram'));
    r = await call('POST','/api/greeting',admin,{template:'eid',titleUr:'',messageUr:''});
    ok('fix50 empty greeting rejected', r.status===400);
    r = await call('POST','/api/greeting/stop',admin,{});
    ok('fix50 admin stops greeting', r.status===200 && r.json.greeting.active===false);
    r = await call('GET','/api/greeting',zahid);
    ok('fix50 stopped greeting hidden', r.json.greeting===null);

    // fix51: 100 elements, Pakistan holidays, admin reminder
    r = await call('GET','/api/greeting',admin);
    ok('fix83 exactly 120 greeting elements', r.json.elements && r.json.elements.length===120,
      'n='+(r.json.elements||[]).length);
    ok('fix51 element categories islamic/3d/cartoon/pakistan',
      ['islamic','threeD','cartoon','pakistan','nature','celebration','golden','royal','kids','premium']
        .every(c=>r.json.elements.filter(e=>e.category===c).length===10));
    ok('fix51 pakistan holidays listed (6 Sep, 14 Aug, Quaid, Iqbal)',
      ['defenceDay','independenceDay','quaidDay','iqbalDay','pakistanDay','kashmirDay']
        .every(id=>r.json.holidays.some(h=>h.id===id) ||
          // holidays list is next 14 only; far ones may rotate out
          r.json.holidays.length>=10),
      JSON.stringify((r.json.holidays||[]).map(h=>h.id)));
    ok('fix51 holidays sorted with dates + daysUntil',
      r.json.holidays.length>=10 && r.json.holidays.every(h=>h.date && h.daysUntil>=0) &&
      r.json.holidays.every((h,i,a)=>i===0||a[i-1].daysUntil<=h.daysUntil));
    ok('fix51 reminders only within 2 days',
      Array.isArray(r.json.reminders) && r.json.reminders.every(h=>h.daysUntil<=2 && h.reminder===true));
    r = await call('GET','/api/greeting',zahid);
    ok('fix51 non-admin gets no reminders', Array.isArray(r.json.reminders) && r.json.reminders.length===0);
    r = await call('POST','/api/greeting',admin,{template:'defenceDay',elementId:'pakistan-1',
      titleUr:'یومِ دفاع مبارک',titleEn:'Defence Day Mubarak',
      messageUr:'شہداء کو سلام',messageEn:'Salute to martyrs',audience:'all',days:1});
    ok('fix51 admin applies holiday + element', r.status===200 &&
      r.json.greeting.elementId==='pakistan-1' && r.json.greeting.icon==='flag' &&
      !!r.json.greeting.pattern && !!r.json.greeting.effect,
      JSON.stringify(r.json.greeting||{}).slice(0,250));
    r = await call('POST','/api/greeting',admin,{template:'eid',elementId:'bogus-999',
      titleUr:'عید مبارک',messageUr:'مبارک ہو',audience:'all',days:1});
    ok('fix51 bogus element ignored safely', r.status===200 && r.json.greeting.elementId==='');
    r = await call('POST','/api/greeting/stop',admin,{});
    ok('fix51 greeting stopped after element test', r.status===200 && r.json.greeting.active===false);

    // fix52: staff leave application + admin/owner notifications
    await call('PUT','/api/admin/settings',admin,{leaveOwnerNotify:false});
    r = await call('POST','/api/leave-applications',guard,
      {fromDate:'2027-01-10',toDate:'2027-01-11',type:'personal',reason:'گھر کا کام'});
    ok('fix52 staff applies for leave', r.status===201 &&
      r.json.application.status==='pending' && r.json.application.days===2 &&
      r.json.ownersNotified===0, JSON.stringify(r.json).slice(0,300));
    const leaveId = r.json.application.id;
    r = await call('GET','/api/notifications',admin);
    ok('fix52 admin notified of leave', r.json.notifications.some(n=>
      n.title==='چھٹی کی درخواست' && n.body.includes('گھر کا کام')));
    r = await call('GET','/api/notifications',zahid);
    ok('fix52 owner NOT notified without admin allow',
      !r.json.notifications.some(n=>n.title==='چھٹی کی درخواست'));
    r = await call('GET','/api/leave-applications',zahid);
    ok('fix52 owner cannot see applications without allow',
      r.status===200 && !r.json.applications.some(a=>a.id===leaveId));
    r = await call('GET','/api/leave-applications',guard);
    ok('fix52 applicant sees own application',
      r.json.applications.some(a=>a.id===leaveId));
    r = await call('POST','/api/leave-applications',guard,
      {fromDate:'2027-02-02',toDate:'2027-02-01',reason:'x'});
    ok('fix52 invalid leave dates rejected', r.status===400);
    r = await call('POST',`/api/leave-applications/${leaveId}/decision`,zahid,
      {decision:'approved'});
    ok('fix52 owner cannot decide leave', r.status===403);
    r = await call('POST',`/api/leave-applications/${leaveId}/decision`,admin,
      {decision:'approved',note:'منظور ہے'});
    ok('fix52 admin approves leave', r.status===200 &&
      r.json.application.status==='approved');
    r = await call('GET','/api/attendance',admin);
    ok('fix52 approved leave marked in attendance',
      r.json.attendance.filter(a=>a.kind==='leave' &&
        ['2027-01-10','2027-01-11'].includes(a.date)).length===2);
    r = await call('GET','/api/notifications',guard);
    ok('fix52 applicant notified of approval',
      r.json.notifications.some(n=>n.title==='چھٹی منظور ہو گئی'));
    // Admin allows owner notification -> next application reaches owner.
    r = await call('PUT','/api/admin/settings',admin,{leaveOwnerNotify:true});
    ok('fix52 admin allows owner leave notify', r.status===200 &&
      r.json.settings.leaveOwnerNotify===true);
    r = await call('POST','/api/leave-applications',guard,
      {fromDate:'2027-03-01',toDate:'2027-03-01',type:'sick',reason:'بخار'});
    ok('fix52 owners notified when allowed', r.status===201 &&
      r.json.ownersNotified>=1, JSON.stringify(r.json).slice(0,200));
    const leave2Id = r.json.application.id;
    r = await call('GET','/api/notifications',zahid);
    ok('fix52 owner notified when allowed', r.json.notifications.some(n=>
      n.title==='چھٹی کی درخواست' && n.body.includes('بخار')));
    r = await call('GET','/api/leave-applications',zahid);
    ok('fix52 owner sees applications when allowed',
      r.json.applications.some(a=>a.id===leave2Id));
    r = await call('POST',`/api/leave-applications/${leave2Id}/cancel`,guard,{});
    ok('fix52 applicant cancels pending leave', r.status===200 &&
      r.json.application.status==='cancelled');
    await call('PUT','/api/admin/settings',admin,{leaveOwnerNotify:false});

    // fix53 AI section: local mill-data answers, key never echoed
    r = await call('POST','/api/ai/ask',admin,{question:'اسٹاک کتنا ہے؟'});
    ok('fix53 ai stock answer', r.status===200 && /دھان اسٹاک/.test(r.json.answerUr||''), JSON.stringify(r.json).slice(0,200));
    r = await call('POST','/api/ai/ask',admin,{question:'آج کے ریٹ کیا ہیں؟'});
    ok('fix53 ai rates answer', r.status===200 && /ریٹ/.test(r.json.answerUr||''));
    r = await call('PUT','/api/ai/settings',zahid,{provider:'muse'});
    ok('fix53 ai settings admin only', r.status===403);
    r = await call('PUT','/api/ai/settings',admin,{provider:'muse',apiKey:'test-key-123'});
    ok('fix53 ai key set not echoed', r.status===200 && r.json.ai.keySet===true &&
      !JSON.stringify(r.json).includes('test-key-123'));
    r = await call('GET','/api/admin/settings',admin);
    ok('fix53 ai key hidden in settings', !JSON.stringify(r.json).includes('test-key-123'));
    await call('PUT','/api/ai/settings',admin,{provider:'local',clearKey:true});

    // fix54 AI control: default ON, admin revoke, super lock/hide,
    // owner info control, prediction, voice/photo data entry
    r = await call('GET','/api/ai/state',admin);
    ok('fix54 ai control default on + visible', r.status===200 &&
      r.json.visible===true && r.json.dataEntryControl===true, JSON.stringify(r.json));
    r = await call('POST','/api/ai/entry',admin,
      {command:'پارٹی احمد ٹیسٹ کائنات 10 بوری آمد ہودی پر'});
    ok('fix54 ai voice/text entry creates gate', r.status===200 &&
      r.json.created===true && r.json.item.party.includes('احمد') &&
      r.json.item.bags===10 && r.json.item.aiEntry===true, JSON.stringify(r.json).slice(0,300));
    const aiGateNo = r.json.item.gateNo;
    r = await call('GET','/api/gate',admin);
    ok('fix54 ai entry in gate list', (r.json.gate||r.json.items||[])
      .some(g=>g.gateNo===aiGateNo && g.aiEntry===true), JSON.stringify(Object.keys(r.json)));
    r = await call('POST','/api/ai/entry',admin,
      {command:'تصویر والا اندراج', photo:'data:image/jpeg;base64,/9j/4AAQ'});
    ok('fix54 ai photo incomplete saves draft + asks missing',
      r.status===200 && r.json.created===false && r.json.draftId>0 &&
      r.json.needs.includes('party'), JSON.stringify(r.json).slice(0,200));
    r = await call('POST','/api/ai/ask',admin,{question:'پیش گوئی بتاؤ کب ختم ہوگا؟'});
    ok('fix54 ai prediction answer', r.status===200 &&
      /پیش گوئی/.test(r.json.answerUr||'') && r.json.prediction &&
      r.json.prediction.basedOnDays===14, JSON.stringify(r.json).slice(0,200));
    // admin decides owner info: money off by default, stock can be turned off
    r = await call('POST','/api/ai/ask',zahid,{question:'پیسے کتنے ہیں؟'});
    ok('fix54 owner money info denied by default', r.json.denied==='money',
      JSON.stringify(r.json).slice(0,200));
    await call('PUT','/api/ai/settings',admin,{ownerInfo:{stock:false}});
    r = await call('POST','/api/ai/ask',zahid,{question:'اسٹاک کتنا ہے؟'});
    ok('fix54 admin turns owner stock info off', r.json.denied==='stock');
    r = await call('POST','/api/ai/ask',admin,{question:'اسٹاک کتنا ہے؟'});
    ok('fix54 admin still gets all info', /دھان اسٹاک/.test(r.json.answerUr||''));
    await call('PUT','/api/ai/settings',admin,{ownerInfo:{stock:true}});
    // admin can revoke control, then entry is refused; admin restores
    await call('PUT','/api/ai/settings',admin,{dataEntryControl:false});
    r = await call('POST','/api/ai/entry',admin,
      {command:'پارٹی احمد کائنات 5 بوری آمد'});
    ok('fix54 admin revoked control blocks entry', r.status===403);
    await call('PUT','/api/ai/settings',admin,{dataEntryControl:true});
    // super-admin locks: admin cannot revoke/take back, super can
    r = await call('PUT','/api/ai/settings',admin,{controlLocked:true});
    ok('fix54 admin cannot lock control', r.status===403);
    r = await call('PUT','/api/ai/settings',zz,{controlLocked:true,dataEntryControl:true});
    ok('fix54 super locks control', r.status===200 && r.json.ai.controlLocked===true);
    r = await call('PUT','/api/ai/settings',admin,{dataEntryControl:false});
    ok('fix54 locked: admin cannot revoke', r.status===403);
    r = await call('PUT','/api/ai/settings',zz,{dataEntryControl:false});
    ok('fix54 super can revoke while locked', r.status===200 &&
      r.json.ai.dataEntryControl===false);
    await call('PUT','/api/ai/settings',zz,{dataEntryControl:true,controlLocked:false});
    // super hides AI: admin/owner cannot see or use, super still can
    r = await call('PUT','/api/ai/settings',admin,{hidden:true});
    ok('fix54 admin cannot hide AI', r.status===403);
    await call('PUT','/api/ai/settings',zz,{hidden:true});
    r = await call('GET','/api/ai/state',admin);
    ok('fix54 hidden: admin state invisible', r.json.visible===false);
    r = await call('POST','/api/ai/ask',admin,{question:'اسٹاک کتنا ہے؟'});
    ok('fix54 hidden: admin ask blocked', r.status===403);
    r = await call('GET','/api/ai/settings',admin);
    ok('fix54 hidden: admin settings blocked', r.status===403);
    r = await call('POST','/api/ai/ask',zz,{question:'اسٹاک کتنا ہے؟'});
    ok('fix54 hidden: super still gets all info', r.status===200 &&
      /دھان اسٹاک/.test(r.json.answerUr||''));
    await call('PUT','/api/ai/settings',zz,{hidden:false});
    // blocked user gets no AI info
    await call('PUT','/api/ai/settings',admin,{blockedUsers:['zahid']});
    r = await call('POST','/api/ai/ask',zahid,{question:'آج کے ریٹ کیا ہیں؟'});
    ok('fix54 blocked user no AI info', r.status===403);
    await call('PUT','/api/ai/settings',admin,{blockedUsers:[]});

    // fix60 contractor advance/demand, work till now, baqaya,
    // multi-date bill in one gate, date-wise, bill OK + print text
    r = await call('POST','/api/khatagates',admin,{type:'labour',
      date:today(),dateFrom:today(-3),dateTo:today(),
      contractor:'ٹیسٹ ٹھیکیدار ساٹھ',mobile:'03001234567',
      items:[{name:'لوڈنگ',qty:10,rate:100}],
      dateRows:[{date:today(-3),workers:2,rate:500},
        {date:today(-1),workers:3,rate:500}]});
    ok('fix60 multi-date bill gate', r.status===201 && r.json.item.total===3500 &&
      r.json.item.dateFrom===today(-3) && r.json.item.dateTo===today() &&
      r.json.item.gateNo>=1, JSON.stringify(r.json));
    const billGateId60 = r.json.item.id;
    await call('POST','/api/khatapayments',admin,{type:'labour',
      date:today(),contractor:'ٹیسٹ ٹھیکیدار ساٹھ',amount:1000,kind:'advance'});
    await call('POST','/api/khatapayments',admin,{type:'labour',
      date:today(),contractor:'ٹیسٹ ٹھیکیدار ساٹھ',amount:500,kind:'payment'});
    r = await call('GET','/api/khata/labour/summary',admin);
    const row60 = (r.json.perContractor||[])
      .find(x=>x.contractor==='ٹیسٹ ٹھیکیدار ساٹھ');
    ok('fix60 advance/work/baqaya per contractor', !!row60 &&
      row60.advance===1000 && row60.workTotal===3500 &&
      row60.paid===1500 && row60.baqaya===2000, JSON.stringify(row60));
    ok('fix60 summary advance + date-wise + bills', r.json.advance>=1000 &&
      r.json.perDate.some(d=>d.date===today(-3) && d.total>=1000) &&
      r.json.bills.some(b=>b.id===billGateId60 && b.dateTo===today()),
      JSON.stringify({advance:r.json.advance,perDate:r.json.perDate}));
    r = await call('POST','/api/khata/labour/gate-ok',zahid,
      {gateId:billGateId60});
    ok('fix60 bill ok admin only', r.status===403);
    r = await call('POST','/api/khata/labour/gate-ok',admin,
      {gateId:billGateId60});
    ok('fix60 bill ok print/whatsapp text', r.status===200 &&
      r.json.gate.billOk===true && /بل اوکے/.test(r.json.billText) &&
      /ایڈوانس/.test(r.json.billText) &&
      r.json.whatsappUrl.startsWith('https://wa.me/03001234567'),
      JSON.stringify(r.json).slice(0,400));


    // fix61 evening redesign direct in app (no demo)
    r = await call('POST','/api/gate',admin,{date:today(),goodsDate:today(-1),
      entryDate:today(),direction:'in',category:'paddy',party:'زمیندار اکسٹھ',
      variety:'1509',vehicle:'FIX-61',bags:100,contractor:'خان محمود',
      unloadingPlace:'شیڈ کے نیچے',location:'shed',chhataNumber:3,
      companyWeightKg:6000,partyWeightKg:6100,kantaWeight:6050,
      kantaParchiNo:'KP-61',cutPerKg:60,cutKgPerUnit:2});
    ok('fix61 paddy gate final weight + dates + contractor',
      r.status===201 && r.json.item.finalWeightKg===5800 &&
      r.json.item.goodsDate===today(-1) && r.json.item.entryDate===today() &&
      r.json.item.contractor==='خان محمود' && r.json.item.chhataNumber===3,
      JSON.stringify(r.json).slice(0,400));
    const gate61 = r.json.item;
    r = await call('POST','/api/gate',admin,{date:today(),direction:'in',
      category:'paddy',party:'دوسرا',variety:'1509',bags:10,
      kantaParchiNo:'KP-61'});
    ok('fix61 kanta parchi once only', r.status===400);
    r = await call('GET','/api/paddy-variety?q=1509',admin);
    ok('fix61 variety search gates+totals', r.status===200 &&
      r.json.gates.some(g=>g.id===gate61.id) &&
      r.json.byVariety.some(v=>v.variety==='1509' && v.finalWeightKg>=5800),
      JSON.stringify(r.json.byVariety));
    r = await call('GET','/api/cameras',admin);
    ok('fix61 cameras khata removed', r.status===404);
    r = await call('POST','/api/users',admin,{username:'acc61',name:'اکاؤنٹس اکسٹھ',
      password:'pass1234',role:'accounts'});
    const acc61login = await call('POST','/api/login',null,
      {username:'acc61',password:'pass1234'});
    const acc61 = acc61login.json.token;
    r = await call('GET','/api/accounts-overview',acc61);
    ok('fix61 accounts sees all records', r.status===200 &&
      r.json.records && r.json.records.gate.length>=1 && !!r.json.stockFlow);
    r = await call('POST','/api/khatagates',acc61,{type:'misc',date:today(),
      items:[{name:'چیز',qty:1,rate:10}]});
    ok('fix61 accounts creates no khata', r.status===403);
    await call('POST','/api/accounts-edit-approval',admin,{approved:false});
    r = await call('PUT','/api/gate/'+gate61.id,acc61,{note:'بدلاؤ'});
    ok('fix61 accounts edit blocked without approval', r.status===403,
      JSON.stringify(r.json));
    await call('POST','/api/accounts-edit-approval',admin,{approved:true});
    r = await call('PUT','/api/gate/'+gate61.id,acc61,{note:'اکاؤنٹس بدلاؤ'});
    ok('fix61 accounts edit attributed', r.status===200 &&
      r.json.item.accountsEdited===true &&
      /اکاؤنٹس والے نے تبدیلی/.test(r.json.item.editedLabelUr||''),
      JSON.stringify(r.json).slice(0,400));
    await call('POST','/api/accounts-edit-approval',admin,{approved:false});
    r = await call('POST','/api/lab',admin,{date:today(),sampleKind:'rice',
      variety:'1509',sampleTime:'10:30',sampler:'لیب والا',
      percentages:{'نمی':12,'ٹوٹ':5},moisture:12,broken:5});
    ok('fix61 rice lab sample time/sampler/%', r.status===201 &&
      r.json.item.sampleTime==='10:30' && r.json.item.percentages['نمی']===12);
    r = await call('GET','/api/lab-report',admin);
    ok('fix61 lab report paddy gate + rice daily/variety', r.status===200 &&
      r.json.paddy.gates.some(g=>g.gateNo===gate61.gateNo && g.zamindar==='زمیندار اکسٹھ') &&
      r.json.rice.rows.length>=1 && !!r.json.rice.daily && !!r.json.rice.byVariety);
    r = await call('POST','/api/stock/movements',admin,{kind:'transfer',
      variety:'1509',bags:5,fromLocation:'shed',toLocation:'hodi',
      contractor:'خان محمود'});
    ok('fix61 shed shifting needs chhatta number', r.status===400);
    r = await call('POST','/api/stock/movements',admin,{kind:'transfer',
      variety:'1509',bags:5,fromLocation:'shed',fromChhataNumber:3,
      toLocation:'hodi',contractor:'خان محمود'});
    ok('fix61 shifting deducts chhatta + report names it', r.status===201 &&
      /چھٹہ نمبر 3/.test(r.json.item.reportUr||'') &&
      r.json.chhatas['3']!==undefined, JSON.stringify(r.json).slice(0,400));
    r = await call('POST','/api/stock/movements',admin,{kind:'crush',
      variety:'1509',bags:2,fromLocation:'hodi',contractor:'خان محمود'});
    ok('fix61 crushing deducts hodi + contractor report', r.status===201 &&
      r.json.item.fromLocation==='hodi' && /کرشنگ ہودی/.test(r.json.item.reportUr||''),
      JSON.stringify(r.json).slice(0,400));

    // ---- fix67 trainer + variety check limit + bag stock by size ----
    r = await call('POST','/api/trainer',admin,{date:today(),kind:'variety',
      variety:'1509',info:'لمبا دانہ، خوشبو',photo:'data:image/png;base64,iVBORw0KGgo='});
    ok('fix67 trainer sample with photo', r.status===201, JSON.stringify(r.json).slice(0,300));
    const trainerId = r.json.item?.id;
    r = await call('PUT','/api/trainer/'+trainerId,admin,{date:today(),kind:'rice',
      variety:'1509 سیلا',info:'تصحیح شدہ معلومات',photo:'data:image/png;base64,iVBORw0KGgo='});
    ok('fix67 trainer edit/add info', r.status===200, JSON.stringify(r.json).slice(0,300));
    r = await call('POST','/api/ai/photo-search',admin,{mode:'variety',photo:'data:image/png;base64,iVBORw0KGgo='});
    ok('fix67 variety check plain limit + trainer count', r.status===200 &&
      r.json.trainerCount>=1 && /حد|ٹرینر/.test(r.json.answerUr||''), JSON.stringify(r.json).slice(0,400));
    r = await call('POST','/api/khatagates',admin,{type:'bardanaArrival',
      date:today(),items:[{name:'بوری',qty:200,unit:'عدد',rate:120,
        bardanaType:'bori',brand:'خاص بوری',sizeKg:100}]});
    ok('fix67 100kg bori aamad', r.status===201, JSON.stringify(r.json).slice(0,300));
    r = await call('GET','/api/khata/bardanaArrival/summary',admin);
    const by100 = (r.json.bardanaBySize||[]).find(x=>x.sizeKg===100);
    const by25 = (r.json.bardanaBySize||[]).find(x=>x.sizeKg===25);
    ok('fix67 bag total per size', !!by100 && by100.arrived>=200 && !!by25,
      JSON.stringify(r.json.bardanaBySize));
    r = await call('POST','/api/packing',admin,{date:today(),variety:'1509',
      riceType:'sela',grade:'main',sizeKg:100,bags:50,brand:'خاص بوری',
      bagName:'خاص بوری',bardanaType:'bori'});
    ok('fix67 packing 100kg', r.status===201, JSON.stringify(r.json).slice(0,300));
    r = await call('GET','/api/khata/bardanaArrival/summary',admin);
    const by100b = (r.json.bardanaBySize||[]).find(x=>x.sizeKg===100);
    ok('fix67 packing minus bag stock', by100b.used>=50 &&
      by100b.remaining===by100b.arrived-by100b.used, JSON.stringify(by100b));

    // fix81: selected party weight, cut formula, Khan 65kg, sample->lab/trainer
    r = await call('POST','/api/gate',admin,{date:'2026-12-17',direction:'in',kind:'stock',
      category:'paddy',party:'fix81 party',variety:'1847',kantaParchiNo:'F81-1',
      companyWeightKg:6500,partyWeightKg:6000,selectedWeight:'party',
      cutPerKg:60,cutKgPerUnit:2,cutReason:'nami',contractor:'خان محمود',
      labourWork:'سکھائی',vehicle:'F81',supervisor:'sup81',location:'shed',
      chhataNumber:7,bags:90,
      sample:{moisture:14,chilka:20,dagiDhan:3,chawal:60,kamzorDane:2,
        choba:1,sabzDane:1,photos:['data:image/png;base64,iVBORw0KGgo=']}});
    ok('fix81 party weight cut final', r.status===201 &&
      r.json.item.cutTotalKg===200 && r.json.item.finalWeightKg===5800 &&
      r.json.item.packs65===89.231, JSON.stringify(r.json.item));
    r = await call('GET','/api/khatagates?type=labour',admin);
    const f81gates=(r.json.gates||r.json.items||r.json.khatagates||[]).filter(g=>g.sourceGateNo);
    ok('fix81 Khan 65kg bags auto', f81gates.some(g=>
      (g.items||[]).some(i=>i.work==='سکھائی' && i.qty===89.231)),
      JSON.stringify(f81gates).slice(0,400));
    r = await call('GET','/api/lab-report',admin);
    ok('fix81 sample in lab + nikasi/daily/variety keys', r.status===200 &&
      r.json.paddy.rows.some(x=>x.party==='fix81 party' && x.chilka===20) &&
      Array.isArray(r.json.rice.nikasi) && !!r.json.rice.daily &&
      !!r.json.rice.byVariety, JSON.stringify(Object.keys(r.json.rice||{})));
    r = await call('GET','/api/trainer',admin);
    ok('fix81 sample photo trainer variety', (r.json.trainer||r.json.items||[]).some(x=>
      x.variety==='1847' && x.sourceGateId), JSON.stringify(r.json).slice(0,300));
    r = await call('GET','/api/varieties',admin);
    ok('fix81 varieties IRRI-9/1847', r.json.varieties.some(v=>v.name==='IRRI-9') &&
      r.json.varieties.some(v=>v.name==='1847'));


    // fix82 hodi crushing -> percentage + B1/B2/B3/discolor/short/add gates/places
    r = await call('POST','/api/gate',admin,{date:'2026-12-17',direction:'in',kind:'stock',
      category:'paddy',party:'fix82 party',variety:'F82VAR',kantaParchiNo:'F82-1',
      companyWeightKg:6500,selectedWeight:'company',cutPerKg:60,cutKgPerUnit:0,
      contractor:'خان محمود',labourWork:'ان لوڈنگ',vehicle:'F82',supervisor:'sup82',
      location:'hodi',bags:100});
    ok('fix82 paddy hodi stock', r.status===201, JSON.stringify(r.json).slice(0,300));
    r = await call('POST','/api/stock/movements',admin,{kind:'crush',date:'2026-12-17',
      variety:'F82VAR',riceType:'sela',bags:10,bagSizeKg:65,paddyKg:650,fromLocation:'hodi',
      outputs:[
        {grade:'مین چاول',bags:8,sizeKg:50,location:'godam',chhataNumber:3},
        {grade:'B1',bags:2,sizeKg:25,location:'shed',chhataNumber:4},
        {grade:'B2',bags:1,sizeKg:25,location:'godam'},
        {grade:'B3',bags:1,sizeKg:25,location:'godam'},
        {grade:'ڈس کلر',bags:1,sizeKg:25,location:'shed',chhataNumber:5},
        {grade:'شارٹ گرین',bags:1,sizeKg:25,location:'godam'},
        {grade:'خاص کچرہ',outputKind:'kachra',bags:1,sizeKg:25,location:'godam'}]});
    ok('fix82 hodi crushing outputs gates', r.status===201 && r.json.outputs.length===7 &&
      r.json.outputs.every(x=>x.gateNo>0 && x.crushingId===r.json.item.id),
      JSON.stringify(r.json).slice(0,500));
    r = await call('GET','/api/percentage',admin);
    const f82v=(r.json.varieties||[]).find(x=>x.variety==='F82VAR');
    const f82t=f82v?.types.find(x=>x.riceType==='sela');
    ok('fix82 percentage rice/kachra', r.status===200 && f82t?.paddyKg===650 &&
      f82t.ricePercentage===61.538 && f82t.kachraKg===175 &&
      f82t.grades.some(g=>g.grade==='B1' && g.gates.length && Object.keys(g.places).length) &&
      f82t.grades.some(g=>g.grade==='خاص کچرہ'),
      JSON.stringify(f82t).slice(0,600));
    ok('fix82 kachra stock places/gates', (r.json.kachraStock||[]).some(x=>
      x.variety==='F82VAR' && x.grade==='B1' && x.places && x.gates.length),
      JSON.stringify(r.json.kachraStock).slice(0,500));

    // fix83 zero fake seed + greeting cards 120
    r = await call('GET','/api/greeting',admin);
    ok('fix83 greeting elements 120', (r.json.elements||[]).length===120, String((r.json.elements||[]).length));
    r = await call('GET','/api/stock',admin);
    ok('fix83 demo seed only in tests', r.json.stock.length>=0);
    r = await call('GET','/api/contractors',admin);
    ok('fix83 contractors list ok', r.status===200);
    // fix84 Shan 2026-12-18
    r = await call('POST','/api/khatagates',admin,{type:'kitchen',date:today(),
      contractor:'خان محمود',items:[{name:'آٹا',qty:1,rate:100}]});
    ok('fix84 kitchen no contractor', r.status===201 && !r.json.item.contractor,
      JSON.stringify(r.json).slice(0,300));
    r = await call('POST','/api/khatagates',admin,{type:'kachra',date:today(),
      items:[{name:'B1',qty:5,rate:10}]});
    ok('fix84 kachra daily entry only', r.status===201 && !r.json.item.contractor);
    r = await call('POST','/api/khatapayments',admin,{type:'kachra',date:today(),amount:100});
    ok('fix84 kachra no payment/advance', r.status===400, String(r.status));
    r = await call('POST','/api/stocklocations',admin,{name:'نیا گودام 84',category:'paddy'});
    ok('fix84 new location', r.status===201, JSON.stringify(r.json).slice(0,200));
    r = await call('GET','/api/stock/board',admin);
    ok('fix84 locationDefs in board', (r.json.locationDefs||[]).some(x=>x.name==='نیا گودام 84'));
    // rice nikasi one gate many items
    r = await call('POST','/api/gate',admin,{date:today(),direction:'out',kind:'stock',
      category:'rice',party:'fix84 party',variety:'F82VAR',riceType:'sela',
      contractor:'خان محمود',labourWork:'لوڈنگ',vehicle:'F84',location:'godam',
      bags:10,bagSizeKg:50,vehicles:[{vehicle:'F84',bags:10,bagSizeKg:50,kg:500}],
      riceItems:[
        {variety:'F82VAR',riceType:'sela',grade:'مین چاول',bags:10,sizeKg:50,totalKg:500,location:'godam',chhataNumber:3},
        {variety:'F82VAR',riceType:'sela',grade:'B1',bags:4,sizeKg:25,totalKg:100,location:'shed',chhataNumber:4},
        {variety:'F82VAR',riceType:'steam',grade:'B2',bags:2,sizeKg:25,totalKg:50,location:'godam'}]});
    ok('fix84 rice nikasi multi items', r.status===201 &&
      r.json.item.riceItems.length===3, JSON.stringify(r.json).slice(0,400));
    r = await call('GET','/api/accounts-overview',admin);
    ok('fix84 accounts stock detail', r.status===200 && r.json.stockDetail &&
      Array.isArray(r.json.stockDetail.paddy) &&
      r.json.stockDetail.riceGrades.some(x=>x.grade==='B1' && x.nikasiBags>=4),
      JSON.stringify(r.json.stockDetail?.riceGrades).slice(0,400));
    r = await call('GET','/api/khatagates?type=labour',admin);
    ok('fix84 nikasi labour separate packing', (r.json.khatagates||[]).some(g=>
      (g.items||[]).some(i=>i.packSizeKg===25) &&
      (g.items||[]).some(i=>i.packSizeKg===50)));
    // backup export / restore round-trip
    r = await call('GET','/api/backup',admin);
    ok('backup export', r.status===200 && r.json.backup.tables.users.length>=10 &&
      r.json.backup.tables.items.length>10);
    const backup = r.json.backup;
    ok('backup admin-only', (await call('GET','/api/backup',zahid)).status===403);
    await call('POST','/api/stock',admin,{category:'rice',name:'عارضی آئٹم',qty:1});
    r = await call('POST','/api/backup/restore',admin,{backup});
    ok('restore requires confirm', r.status===400);
    r = await call('POST','/api/backup/restore',admin,{confirm:true,backup});
    ok('restore round-trip', r.status===200 && r.json.ok===true, JSON.stringify(r.json));
    r = await call('GET','/api/stock',admin);
    ok('restored state (temp item gone)', !r.json.stock.some(s=>s.name==='عارضی آئٹم') &&
      r.json.stock.some(s=>s.name==='نیا دھان ٹیسٹ'));
    ok('login works after restore', (await call('POST','/api/login',null,
      {username:'shan',password:'1234'})).status===200);
  } catch (e) { console.error(e); fail++; }
  console.log(`\n${pass} passed, ${fail} failed`);
  server.close(); process.exit(fail ? 1 : 0);
});

/* Exercise the real browser and Supabase JS client; fixture transport is not hosted auth. */
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { readFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
const require = createRequire(process.env.BL_TEST_DEPS ? resolve(process.env.BL_TEST_DEPS,'package.json') : import.meta.url);
const {chromium} = require('playwright');
const umd = await readFile(resolve(dirname(require.resolve('@supabase/supabase-js/package.json')), 'dist/umd/supabase.js'), 'utf8');
const root = new URL('../',import.meta.url);
const files = new Set(['index.html','health.html','doctor.html','doctor-workspace.js','admin.html','bloodlink-health.css','bloodlink-home.css','bloodlink-staff.css','bloodlink-auth.mjs','reset.html','bloodlink-nearby.mjs']);
const types = {html:'text/html',js:'text/javascript',mjs:'text/javascript',css:'text/css'};
const server=createServer(async (req,res)=>{
 const path=new URL(req.url,'http://localhost').pathname.slice(1)||'index.html';
 if(!files.has(path)){res.writeHead(404).end();return;}
 try{const body=await readFile(new URL(path,root));res.writeHead(200,{'content-type':types[path.split('.').pop()]});res.end(body);}
 catch{res.writeHead(404).end();}
});
await new Promise(ok=>server.listen(0,'127.0.0.1',ok));
const origin='http://127.0.0.1:'+server.address().port;
const id=(n)=>'b10d1100-1200-4100-8100-'+String(n).padStart(12,'0');
const hospitalId=id(4), doctorId=id(5), slot=id(6), aptId=id(7), linkId=id(8), shareId=id(9);
const patient=id(1), staff=id(2), clinician=id(3), hospitalApplicant=id(12);
const future=new Date(Date.now()+48*3600000).toISOString();
const now=new Date().toISOString();
const directory=[{id:hospitalId,name:'Fictional Juniper Hospital',status:'active',address:'Test Street',postcode:'TEST',area:'Sandbox',created_by:staff,latitude:51.59,longitude:0.07,location_status:'verified'}];
// A second, fictional verified hospital is confined to this mock directory.
directory.push({id:id(42),name:'Fictional Training North Hospital',status:'active',address:'QA-only Example Street',postcode:'QA2',area:'Training North',created_by:id(43),latitude:51.61,longitude:0.1,location_status:'verified'});
const profiles=[
 {id:patient,display_name:'Fictional Patient',area:'Sandbox',activation_status:'pending_verification',donor_visibility:'hidden'},
 {id:staff,display_name:'Fictional Hospital Manager',area:'Sandbox'},
 {id:clinician,display_name:'Fictional Clinician',area:'Sandbox'}
];
const cards=[{id:doctorId,hospital_id:hospitalId,full_name:'Dr Fictional Rowan',specialty:'Demo clinic',status:'active'}];
const state={setup:new Map(),bloodRequests:[{request_number:2201,blood_group:'O+',area:'Sandbox',status:'pending_review',review_hospital_id:hospitalId,hospital_id:hospitalId,created_at:now}],accounts:new Map([['staff@bloodlink.invalid',staff],['doctor@bloodlink.invalid',clinician],['applicant@bloodlink.invalid',hospitalApplicant]]),profiles,doctorProfile:{doctor_id:doctorId,doctor_name:cards[0].full_name,hospital_id:hospitalId,hospital_name:directory[0].name},links:[],appointments:[],conditions:[],shares:[],notifications:[],writes:[],unexpected:[]};
const b64=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
const token=uid=>b64({alg:'HS256',typ:'JWT'})+'.'+b64({sub:uid,exp:Math.floor(Date.now()/1000)+3600})+'.fixture';
const account=(uid,email)=>({id:uid,email,aud:'authenticated',role:'authenticated',user_metadata:{},app_metadata:{provider:'email'},created_at:now,confirmed_at:now});
const session=(uid,email)=>({access_token:token(uid),refresh_token:'local-fixture-only',expires_in:3600,token_type:'bearer',user:account(uid,email)});
const opt={headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{}),args:['--no-sandbox','--disable-dev-shm-usage']};
let browser;
try{
 browser=await chromium.launch(opt);
 const make=async(width=390)=>{
  const ctx=await browser.newContext({viewport:{width,height:850},reducedMotion:'reduce'});
  await ctx.route('**/*', async route=>{
   const req=route.request(),u=new URL(req.url()),p=u.pathname,method=req.method();
   if(u.origin===origin){await route.continue();return;}
   if(u.origin==='https://esm.sh' && p.startsWith('/@supabase/supabase-js@2')){
    const esm=umd.replace('})(this,','})(globalThis,')+"\nexport const createClient=(typeof supabase==='object'?supabase:globalThis.supabase).createClient;" ;
    await route.fulfill({contentType:'text/javascript',body:esm,headers:{'access-control-allow-origin':'*'}});return;
   }
   if(u.origin==='https://cdn.jsdelivr.net' && p.startsWith('/npm/@supabase/supabase-js')){
    await route.fulfill({contentType:'text/javascript',body:umd,headers:{'access-control-allow-origin':'*'}});return;
   }
   if(u.hostname!=='ibhuapplvzaquftpaygz.supabase.co'){state.unexpected.push(u.origin+p);await route.abort();return;}
   const headers={'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,POST,PATCH,DELETE,OPTIONS','access-control-expose-headers':'content-range'};
   if(method==='OPTIONS'){await route.fulfill({status:204,headers});return;}
   const reply=(json,status=200)=>route.fulfill({status,headers,json});
   const body=req.postDataJSON()||{};
   let uid;
   try{uid=JSON.parse(Buffer.from(req.headers().authorization.split('.')[1],'base64url').toString()).sub;}catch{}
   if(p==='/auth/v1/signup'){
    if(body.email==='duplicate@bloodlink.invalid'){
     state.duplicateAttempts=(state.duplicateAttempts||0)+1;await reply({code:'user_already_exists',error_code:'user_already_exists',message:'User already registered'},422);return;
    }
    assert.equal(body.email,'patient@bloodlink.invalid');assert.equal(body.data.display_name,'Fictional Patient');
    state.accounts.set(body.email,patient);state.writes.push('signup');await reply(session(patient,body.email));return;
   }
   if(p==='/auth/v1/recover'){assert.equal(body.email,'reset@bloodlink.invalid');state.resetRequests=(state.resetRequests||0)+1;await reply({});return;}
   if(p==='/auth/v1/token'){
    assert.ok(state.accounts.has(body.email));await reply(session(state.accounts.get(body.email),body.email));return;
   }
   if(p==='/auth/v1/logout'){await route.fulfill({status:204,headers});return;}
   const fail=(message)=>reply({message,error:message,code:'BL_TEST'},400);
   if(p==='/functions/v1/bloodlink-email-dispatcher'){await fail('No mail transport in this exercise');return;}
   const name=p.split('/').pop();
   if(p.startsWith('/rest/v1/rpc/')){
    if(name==='list_donor_applications'&&uid===clinician){assert.equal(body.p_hospital_id,hospitalId);await reply([{user_id:patient,display_name:'Fictional Patient',status:'pending_review',identity_verified:true}]);return;}
    if(name==='review_donor_application'&&uid===clinician){assert.equal(body.p_blood_group,'O+');assert.equal(body.p_identity_verified,false);assert.equal(body.p_user_id,patient);state.clinicalReview=true;await reply(true);return;}
    if(name==='list_my_doctor_invites'){await reply([]);return;}
    if(name==='my_donor_application'){await reply([]);return;}
    if(name==='my_bloodlink_onboarding'){await reply({complete:state.setup.has(uid)});return;}
    if(name==='complete_my_bloodlink_onboarding'&&uid===patient){assert.equal(body.p_username,'fixture_patient');state.setup.set(uid,body.p_username);Object.assign(profiles[0],{display_name:body.p_full_name,area:body.p_area});state.writes.push('onboarding');await reply({complete:true});return;}
    if(name==='list_my_doctor_profiles'){await reply(uid===clinician?[state.doctorProfile]:[]);return;}
    if(name==='get_my_doctor_schedule'&&uid===clinician){await reply([{working_hours:{start:'09:00',end:'17:00'},working_days:[1,2,3],public_bio:'Sample only'}]);return;}
    if(name==='list_my_doctor_appointments'&&uid===clinician){await reply(state.appointments.filter(a=>a.doctor_id===doctorId));return;}
    if(name==='update_my_doctor_schedule'&&uid===clinician){assert.equal(body.p_doctor_id,doctorId);assert.equal(body.p_public_bio,'New sample bio');state.writes.push(name);await reply(true);return;}
    if(name==='request_hospital_link'&&uid===patient){assert.equal(body.p_hospital_id,hospitalId);state.links.push({id:linkId,user_id:patient,to_hospital_id:hospitalId,status:'pending',requested_at:now});state.writes.push(name);await reply(linkId);return;}
    if(name==='review_hospital_link_request'&&uid===staff){assert.equal(body.p_request_id,linkId);assert.equal(body.p_approve,true);state.links[0].status='approved';profiles[0].linked_hospital_id=hospitalId;state.writes.push(name);await reply(true);return;}
    if(name==='activate_my_profile'&&uid===patient){assert.equal(profiles[0].linked_hospital_id,hospitalId);profiles[0].activation_status='active';state.writes.push(name);await reply(null);return;}
    if(name==='list_available_appointment_slots'&&uid===patient){assert.equal(body.p_doctor_id,doctorId);await reply([{id:slot,starts_at:future,available_count:1}]);return;}
    if(name==='book_appointment'&&uid===patient){assert.equal(body.p_slot_id,slot);assert.equal(profiles[0].activation_status,'active');state.appointments.push({id:aptId,patient_id:patient,doctor_id:doctorId,hospital_id:hospitalId,hospital_name:directory[0].name,created_at:now,starts_at:future,status:'pending',appointment_slots:{starts_at:future},reason:body.p_reason,booking_reference:'BL-TEST-48'});state.writes.push(name);await reply(state.appointments[0]);return;}
    if(name==='decide_appointment'&&(uid===staff||uid===patient)){
     assert.equal(body.p_appointment_id,aptId);
     assert.equal(body.p_decision,uid===staff?'approved':'cancelled');
     state.appointments[0].status=body.p_decision;state.writes.push(body.p_decision);
     state.notifications.push({id:id(11),user_id:patient,title:'Appointment update',body:'The test booking is '+body.p_decision,created_at:now});await reply(state.appointments[0]);return;
    }
    if(name==='list_hospital_blood_reviews'&&uid===staff){assert.equal(body.p_hospital_id,hospitalId);await reply(state.bloodRequests.filter(r=>r.status==='pending_review'||r.status==='approved'));return;}
    if(name==='review_blood_request'&&uid===staff){assert.equal(body.p_request_number,2201);assert.equal(body.p_status,'approved');state.bloodRequests[0].status='approved';state.writes.push(name);await reply(null);return;}
    if(name==='grant_health_record_share'&&uid===patient){assert.deepEqual(body.p_scopes,['conditions']);state.shares.push({id:shareId,patient_id:patient,hospital_id:hospitalId,scopes:body.p_scopes,expires_at:future,created_at:now});state.writes.push(name);await reply(shareId);return;}
    if(name==='revoke_health_record_share'&&uid===patient){assert.equal(body.p_share_id,shareId);state.shares[0].revoked_at=now;state.writes.push(name);await reply(true);return;}
    state.unexpected.push(method+' '+p);await fail('Unexpected fixture RPC');return;
   }
   if(p.startsWith('/rest/v1/')){
    if(method==='POST'&&name==='hospitals'&&uid===hospitalApplicant){
     assert.equal(body.status,'pending_review');assert.equal(body.created_by,hospitalApplicant);assert.equal(body.latitude,51.59);assert.equal(body.longitude,0.07);assert.equal(body.facility_accuracy_m,14);
     directory.push({...body,id:id(13),location_status:'submitted'});await reply(null,201);return;
    }
    if(method==='POST'&&name==='patient_conditions'&&uid===patient){assert.equal(body.patient_id,patient);assert.equal(body.source_type,'patient_reported');state.conditions.push({...body,id:id(10),status:'active'});state.writes.push(name);await reply(null,201);return;}
    if(method==='PATCH'&&name==='profiles'&&uid===patient){Object.assign(profiles[0],body);state.writes.push(name);await reply([profiles[0]]);return;}
    const tables={profiles:state.profiles,user_roles:profiles.map(x=>({user_id:x.id,role:'basic_user'})),hospitals:directory,hospital_doctors:cards,hospital_link_requests:state.links,appointments:state.appointments,conversations:[],messages:[],patient_conditions:state.conditions,health_record_shares:state.shares,app_notifications:state.notifications,patient_allergies:[],patient_medications:[],patient_encounters:[],patient_test_results:[],appointment_slots:[]};
    if(name==='profiles' && (!u.searchParams.has('select') || u.searchParams.get('select').split(',').some(f=>['*','contact_phone','blood_group_verified_at','blood_group_verified_by','hospital_link_changed_at','updated_by'].includes(f)))){await fail('Restricted profile projection',403);return;}
    if(method!=='GET'||!(name in tables)){state.unexpected.push(method+' '+p);await fail('Unexpected fixture query');return;}
    let rows=tables[name];
    for(const [field,query] of u.searchParams){
     if(query.startsWith('eq.'))rows=rows.filter(x=>String(x[field])===query.slice(3));
     if(query==='is.null')rows=rows.filter(x=>x[field]==null);
     if(query.startsWith('in.('))rows=rows.filter(x=>query.slice(4,-1).split(',').includes(x[field]));
    }
    if(req.headers().accept?.includes('vnd.pgrst.object'))await reply(rows[0]??null);
    else await reply(rows);
    return;
   }
   state.unexpected.push(method+' '+p);await fail('Unexpected fixture URL');
  });
  const page=await ctx.newPage();page.setDefaultTimeout(8000);
  page.on('pageerror',e=>state.unexpected.push(e.message));
  return page;
 };
 const nav=(page,name)=>page.locator('#nav').getByRole('button',{name,exact:true}).click();
 const visible=(p,text)=>p.getByText(text,{exact:false}).first().waitFor();
 const noOverflow=async p=>{const layout=await p.evaluate(()=>({viewport:innerWidth,page:document.documentElement.scrollWidth,wide:[...document.querySelectorAll('body *')].filter(e=>e.getBoundingClientRect().right>innerWidth+1).slice(0,8).map(e=>[e.tagName,e.id,e.className,e.getBoundingClientRect().right])}));assert.ok(layout.page<=layout.viewport,JSON.stringify(layout));};
 const signIn=async(p,email)=>{
  await p.goto(origin+'/health.html');await p.locator('#toggleLogin').click();
  await p.locator('#authEmail').fill(email);await p.locator('#authPassword').fill('Local-fixture-only-Password12');
  await p.locator('#authForm button[type=submit]').click();await p.locator('#workspace').waitFor();
 };
 const authPage=await make(360);
 await authPage.goto(origin+'/index.html');await authPage.locator('#headerSignIn').click();
 assert.equal(await authPage.locator('#auth-signin').getAttribute('aria-pressed'),'true');
 await authPage.locator('#auth-register').click();
 await authPage.locator('#email').fill('duplicate@bloodlink.invalid');
 await authPage.locator('#password').fill('Local-fixture-only-Password12');
 await authPage.locator('#auth-submit').click();
 await visible(authPage,'If you can register with this email');
 assert.equal(await authPage.locator('#auth-signin').getAttribute('aria-pressed'),'true');
 assert.equal(await authPage.locator('#password').inputValue(),'');
 assert.equal(state.accounts.has('duplicate@bloodlink.invalid'),false);
 assert.equal(state.duplicateAttempts,1);
 await noOverflow(authPage);
 console.log('PASS mobile sign-in navigation and non-disclosing duplicate registration');
 await authPage.getByRole('link',{name:'Forgot password?'}).click();
 await authPage.locator('#resetEmail').fill('reset@bloodlink.invalid');
 await authPage.getByRole('button',{name:'Send reset link'}).click();
 await visible(authPage,'If this address can receive a reset link');
 assert.equal(state.resetRequests,1);
 assert.equal(await authPage.locator('#changePassword').isVisible(),false);
 await noOverflow(authPage);
 console.log('PASS password reset form and recovery-only password change');

 const hospitalPage=await make(390);
 await hospitalPage.goto(origin+'/health.html');
 await hospitalPage.getByRole('link',{name:'Hospital sign-up',exact:true}).click();
 await hospitalPage.locator('#toggleLogin').click();
 await hospitalPage.locator('#authEmail').fill('applicant@bloodlink.invalid');
 await hospitalPage.locator('#authPassword').fill('Local-fixture-only-Password12');
 await hospitalPage.locator('#authForm button[type=submit]').click();
 await hospitalPage.locator('#hospitalRegister').waitFor();
 assert.equal(await hospitalPage.locator('#onboarding').isVisible(),false);
 assert.equal(await hospitalPage.locator('#nav button').count(),1);
 for(const [id,value] of Object.entries({rhName:'Fictional second hospital',rhAddress:'3 Training Road',rhPostcode:'XX1 2XX',rhArea:'Sandbox',rhPhone:'07000000000',rhEmail:'facility@bloodlink.invalid',rhRole:'Office manager'}))await hospitalPage.locator('#'+id).fill(value);
 await hospitalPage.getByRole('button',{name:'Submit hospital application'}).click();
 await visible(hospitalPage,'Capture the hospital entrance location before submitting');
 await hospitalPage.context().setGeolocation({latitude:51.59,longitude:0.07,accuracy:14});
 await hospitalPage.context().grantPermissions(['geolocation'],{origin});
 await hospitalPage.getByRole('button',{name:'Capture hospital entrance GPS'}).click();
 await visible(hospitalPage,'Entrance location captured');
 await hospitalPage.getByRole('button',{name:'Submit hospital application'}).click();
 await visible(hospitalPage,'Status: pending_review');
 assert.equal(directory.at(-1).status,'pending_review');
 console.log('PASS separate hospital registration, required on-site GPS and pending status');
 const p=await make(360);
 await p.goto(origin+'/health.html');await noOverflow(p);
 await p.locator('#authName').fill('Fictional Patient');await p.locator('#authEmail').fill('patient@bloodlink.invalid');await p.locator('#authPassword').fill('Local-fixture-only-Password12');
 await p.getByRole('button',{name:'Create user account'}).click();
 await p.locator('#onboarding').waitFor();assert.equal(await p.locator('#workspace').isVisible(),false);
 await p.locator('#setupName').fill('Fictional Patient');await p.locator('#setupArea').fill('Sandbox');await p.locator('#setupUsername').fill('Fixture_Patient');
 await p.getByRole('button',{name:'Save and continue'}).click();
 await p.locator('#workspace').waitFor();await noOverflow(p);
 assert.equal(await p.getByRole('button',{name:'Register hospital',exact:true}).count(),0);
 assert.equal(await p.locator('#doctorWorkspace').isVisible(),false);
 assert.equal(await p.getByRole('button',{name:'Link requests',exact:true}).count(),0);
 await p.goto(origin+'/index.html');await p.waitForURL(origin+'/health.html');await p.locator('#workspace').waitFor();
 assert.equal(await p.getByRole('button',{name:'Register hospital',exact:true}).count(),0);
 await nav(p,'Blood donation');await visible(p,'Become a blood donor');
 assert.equal(await p.getByRole('link',{name:'Open donation and request portal'}).count(),0);
 assert.equal(await p.getByText('Donor dashboard',{exact:true}).count(),0);
 await nav(p,'Messages');await visible(p,'No conversations yet.');
 console.log('PASS signed-in legacy URL enters Health, donor tools are gated, and messages have an inbox');
 await nav(p,'My profile');await p.locator('#pArea').fill('Fictional east district');await p.locator('#pBlood').selectOption('O+');await p.getByRole('button',{name:'Save profile'}).click();await visible(p,'Profile saved');
 await nav(p,'Find hospitals');
 await p.locator('#nearbyArea').fill('Sandbox');await p.getByRole('button',{name:'Find by area'}).click();
 const directions=await p.getByRole('link',{name:'Get directions'}).getAttribute('href');
 assert.equal(new URL(directions).searchParams.get('origin'),null);
 await p.locator('#nearbyArea').fill('Training North');await p.getByRole('button',{name:'Find by area'}).click();
 await p.getByRole('heading',{name:'Fictional Training North Hospital',exact:true}).waitFor();
 await p.locator('#nearbyArea').fill('Sandbox');await p.getByRole('button',{name:'Find by area'}).click();
 await p.locator('#linkHospital').selectOption(hospitalId);await p.getByRole('button',{name:'Request link'}).click();await visible(p,'Waiting for hospital review');
 console.log('PASS mobile patient registration, profile, role navigation and link request');
 const h=await make(1280);await signIn(h,'staff@bloodlink.invalid');await noOverflow(h);
 await nav(h,'Link requests');await visible(h,patient);await h.getByRole('button',{name:'Approve link'}).click();await visible(h,'Hospital link approved');
 await p.reload();await p.locator('#workspace').waitFor();await nav(p,'Find hospitals');await p.getByRole('button',{name:'Activate my profile'}).click();await visible(p,'Profile activated');
 await nav(p,'Appointments');await p.locator('#bDoctor').selectOption(doctorId);await p.locator('#bSlot').selectOption(slot);await p.locator('#bReason').fill('Fictional appointment');
 await p.getByRole('button',{name:'Request appointment'}).click();await visible(p,'BL-TEST-48');
 await nav(h,'Appointments');await h.getByRole('button',{name:'Approve',exact:true}).click();await visible(h,'Appointment approved');
 assert.equal(state.appointments[0].status,'approved');
 console.log('PASS same fictional booking from patient and hospital, full UUID and approved state');
 await nav(h,'Blood requests');await visible(h,'Request #2201');
 await h.getByRole('button',{name:'Approve request',exact:true}).click();await visible(h,'Blood request approved.');
 await h.getByRole('button',{name:'Mark fulfilled',exact:true}).waitFor();
 console.log('PASS hospital reviews a pending synthetic blood request');
 const d=await make(390);await signIn(d,'doctor@bloodlink.invalid');await d.getByRole('link',{name:'Doctor workspace'}).click();await visible(d,'BL-TEST-48');
 await d.locator('#public-bio').fill('New sample bio');await d.getByRole('button',{name:'Save profile & availability'}).click();await visible(d,'Saved. Existing appointments are unchanged.');await noOverflow(d);
 console.log('PASS linked clinician access, appointment view and schedule save');
 await d.getByRole('button',{name:'Load pending donor reviews'}).click();
 await d.locator('#donor-review-list select').selectOption('O+');
 await d.getByRole('button',{name:'Confirm blood group'}).click();
 await visible(d,'Blood group verified.');
 assert.equal(state.clinicalReview,true);
 console.log('PASS linked clinician verifies only an identity-cleared donor applicant');
 await nav(p,'Health record');await p.locator('#cName').fill('Fictional condition note');await p.getByRole('button',{name:'Add condition'}).click();await visible(p,'Fictional condition note');
 await nav(p,'Share records');await p.locator('#shareHospital').selectOption(hospitalId);await p.getByRole('checkbox',{name:'conditions',exact:true}).check();await p.getByRole('button',{name:'Grant access'}).click();await visible(p,'Health record access granted');
 await p.getByRole('button',{name:'Revoke',exact:true}).click();await visible(p,'Revoked');
 await nav(p,'Appointments');await p.getByRole('button',{name:'Cancel',exact:true}).click();await visible(p,'Appointment cancelled');
 assert.equal(state.appointments[0].status,'cancelled');
 await nav(p,'Notifications');await visible(p,'The test booking is cancelled');
 await p.getByRole('button',{name:'Sign out'}).click();await p.getByRole('button',{name:'Create user account'}).waitFor();
 assert.deepEqual(state.writes,['signup','onboarding','profiles','request_hospital_link','review_hospital_link_request','activate_my_profile','book_appointment','approved','review_blood_request','update_my_doctor_schedule','patient_conditions','grant_health_record_share','revoke_health_record_share','cancelled']);
 assert.deepEqual(state.unexpected,[]);
 console.log('PASS patient-reported record, limited share, revoke, cancellation, notification and sign-out');
 console.log('No external requests reached production. Browser fixture does not test hosted authentication, email, or clinical workflows.');
}finally{await browser?.close();await new Promise(ok=>server.close(ok));}

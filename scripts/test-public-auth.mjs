import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {bindPublicAuth,bindPasswordReset} from '../bloodlink-auth.mjs';
function fixture(overrides={}){
 const el=(value='')=>({value,disabled:false,hidden:false,style:{},dataset:{},attributes:{},setAttribute(k,v){this.attributes[k]=v},removeAttribute(k){delete this.attributes[k]},focus(){}});
 const items={form:el(),email:el(' Example@BLOODLINK.invalid '),password:el('long-fixture-password'),name:el('QA fixture'),nameWrap:el(),title:el(),submit:el(),signin:el(),register:el(),notice:el(),hint:el()};
 const calls=[];
 const auth={signUp:async data=>{calls.push(['signup',data]);return {data:{user:{},session:null}}},signInWithPassword:async data=>{calls.push(['signin',data]);return {data:{user:{}}}},...overrides};
 const flow=bindPublicAuth({auth,...items,redirectTo:'https://example.invalid/health',onSignedIn:async()=>calls.push(['entered'])});
 items.password.value='long-fixture-password';
 return {items,calls,flow};
}
test('first submission and rapid repeats issue exactly one registration',async()=>{
 let release,calls=0;
 const {items,flow}=fixture({signUp:()=>{calls++;return new Promise(resolve=>release=resolve)}});
 const a=flow.submit();await flow.submit();assert.equal(calls,1);assert.equal(items.submit.disabled,true);
 release({data:{session:null}});await a;assert.equal(items.password.value,'');assert.match(items.notice.textContent,/If you can register/);assert.equal(items.signin.attributes['aria-pressed'],'true');
});
test('duplicate and accepted signup use the same public response',async()=>{
 const fresh=fixture(); const duplicate=fixture({signUp:async()=>({error:{code:'user_already_exists',message:'User already registered'}})});
 await fresh.flow.submit();await duplicate.flow.submit();assert.equal(fresh.items.notice.textContent,duplicate.items.notice.textContent);assert.equal(fresh.calls[0][1].email,'example@bloodlink.invalid');
});
test('sign-in permits existing shorter passwords; signup requires a longer one',async()=>{
 const {items,calls,flow}=fixture();
 items.password.value='legacy';await flow.submit();assert.equal(calls.length,0);assert.match(items.notice.textContent,/12 characters/);
 flow.setMode('signin');items.password.value='legacy';await flow.submit();assert.equal(calls[0][0],'signin');assert.equal(calls[1][0],'entered');
});
test('bad credentials and provider limits remain correct and private',async()=>{
 const sign=fixture({signInWithPassword:async()=>({error:{code:'invalid_credentials',message:'private provider details'}})});
 sign.flow.setMode('signin');sign.items.password.value='wrong';await sign.flow.submit();assert.match(sign.items.notice.textContent,/Email or password/);
 const signup=fixture({signUp:async()=>({error:{status:429,message:'private provider details'}})});await signup.flow.submit();assert.match(signup.items.notice.textContent,/Too many attempts/);
});
test('public pages expose both actions and load the shared auth controller',async()=>{
 for(const file of ['index.html','health.html']){
  const html=await readFile(new URL('../'+file,import.meta.url),'utf8');
  assert.match(html,/data-auth-mode="signin"/);assert.match(html,/data-auth-mode="register"/);assert.match(html,/from '\.\/bloodlink-auth\.mjs'/);
 }
});
test('reset needs a recovery session and matching new passwords',async()=>{
 const el=()=>({value:'',hidden:false,dataset:{},querySelector:()=>({})});
 const request=el(),change=el(),email=el(),password=el(),confirm=el(),status=el(),help=el();
 let emit,updated=0,recover=0,signouts=0;
 const auth={onAuthStateChange:f=>emit=f,updateUser:async()=>{updated++;return {}},resetPasswordForEmail:async address=>{assert.equal(address,'test@bloodlink.invalid');recover++;return {}},signOut:async()=>{signouts++}};
 bindPasswordReset({auth,request,change,email,password,confirm,status,help,redirectTo:'https://example.invalid/'});
 const event={preventDefault(){}};
 change.onsubmit(event);assert.equal(updated,0);
 email.value='Test@BloodLink.invalid';request.onsubmit(event);await new Promise(setImmediate);assert.equal(recover,1);
 emit('PASSWORD_RECOVERY',{access_token:'fixture'});
 assert.equal(request.hidden,true);assert.equal(change.hidden,false);
 password.value='test-fixture-one';confirm.value='does-not-match';change.onsubmit(event);assert.equal(updated,0);
 confirm.value=password.value;change.onsubmit(event);await new Promise(setImmediate);
 assert.equal(updated,1);assert.equal(signouts,1);assert.equal(change.hidden,true);
});

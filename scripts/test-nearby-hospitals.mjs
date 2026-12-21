import test from 'node:test';
import assert from 'node:assert/strict';
import {rankHospitals,hospitalDirections,bindNearbyHospitals} from '../bloodlink-nearby.mjs';
const hospitals=[
 {id:1,name:'No pin',status:'active',area:'Ilford',latitude:null,longitude:null},
 {id:2,name:'Near',status:'active',area:'Ilford',location_status:'verified',latitude:51.56,longitude:0},
 {id:3,name:'Pending',status:'pending_review',area:'Ilford',location_status:'verified',latitude:51.55,longitude:0},
 {id:4,name:'Far',status:'active',area:'Other',location_status:'verified',latitude:52,longitude:0},
 {id:5,name:'Unverified pin',status:'active',area:'Other',location_status:'submitted',latitude:51.55,longitude:0}
];
test('only active hospitals are listed and only verified pins are ranked',()=>{
 assert.deepEqual(rankHospitals(hospitals,{origin:{latitude:51.55,longitude:0}}).map(x=>x.id),[2,4,1,5]);
 assert.deepEqual(rankHospitals(hospitals,{area:' ILFORD '}).map(x=>x.id),[2,1]);
 assert.equal(hospitalDirections(hospitals[2]),null);
 assert.equal(hospitalDirections(hospitals[4]),null);
 const url=new URL(hospitalDirections(hospitals[1]));
 assert.equal(url.searchParams.get('destination'),'51.56,0');
 assert.equal(url.searchParams.get('origin'),null);
});
test('request current GPS on click only and keep area fallback after denial',()=>{
 const el=()=>({isConnected:true,addEventListener(name,fn){this[name]=fn;}});
 const form=el(),areaInput=el(),locate=el(),status=el();let reads=0,rows;
 bindNearbyHospitals({hospitals,form,areaInput,locate,status,defaultArea:'Ilford',geolocation:{getCurrentPosition(_ok,fail){reads++;fail({code:1});}},render:r=>rows=r});
 assert.equal(reads,0);assert.equal(rows.length,2);
 locate.click();assert.equal(reads,1);assert.match(status.textContent,/denied/);
 assert.equal(rows.length,2);
});

// Read-only Apple request for the exact profile supplied by the owner.
import {createPrivateKey,sign} from 'node:crypto';
import {writeFileSync} from 'node:fs';
const uuid='67a7e76f-7c02-42c8-acf2-af5c2e2e2d08';
const name='ChaiNothing AppStore';
const out=process.argv[2];
const fail=message=>{console.error(message);process.exit(1);};
if(!out)fail('Profile output path required');
try{
 const fallback=process.env.CHAINOTHING_PROFILE_B64;
 if(fallback){
  const raw=Buffer.from(fallback,'base64');
  if(!raw.length||raw.length>65536)fail('Invalid optional profile secret');
  writeFileSync(out,raw,{mode:0o600});
  console.log('Profile provided by private secret; identity check follows');
 }else{
  const kid=process.env.ASC_KEY_ID,iss=process.env.ASC_ISSUER_ID;
  if(!/^[A-Z0-9]{10}$/.test(kid||'')||! /^[a-f0-9-]{36}$/i.test(iss||''))fail('Missing Apple API configuration');
  const key=createPrivateKey((process.env.ASC_API_KEY_P8||'').replace(/\\n/g,'\n').trim());
  const now=Math.floor(Date.now()/1000),b=v=>Buffer.from(JSON.stringify(v)).toString('base64url');
  const unsigned=b({alg:'ES256',kid,typ:'JWT'})+'.'+b({iss,iat:now,exp:now+300,aud:'appstoreconnect-v1'});
  const token=unsigned+'.'+sign('sha256',Buffer.from(unsigned),{key,dsaEncoding:'ieee-p1363'}).toString('base64url');
  const url=new URL('https://api.appstoreconnect.apple.com/v1/profiles');
  url.searchParams.set('filter[name]',name);url.searchParams.set('filter[profileType]','IOS_APP_STORE');
  url.searchParams.set('fields[profiles]','name,uuid,profileContent,profileState,profileType');url.searchParams.set('limit','200');
  const r=await fetch(url,{headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(30000)});
  if(!r.ok)fail('Apple profile read failed (HTTP '+r.status+'). Use optional private CHAINOTHING_PROFILE_B64 secret if profile read permission is unavailable.');
  const data=await r.json();
  const matches=(data.data||[]).filter(x=>x.attributes?.name===name&&x.attributes?.uuid?.toLowerCase()===uuid&&x.attributes?.profileState==='ACTIVE'&&x.attributes?.profileType==='IOS_APP_STORE');
  if(matches.length!==1)fail('Exact active ChaiNothing profile was not found');
  const raw=Buffer.from(matches[0].attributes.profileContent||'','base64');
  if(!raw.length||raw.length>65536)fail('Invalid Apple profile payload');
  writeFileSync(out,raw,{mode:0o600});
  console.log('Exact Apple profile downloaded (read only)');
 }
}catch{fail('Profile retrieval failed; credential values suppressed');}

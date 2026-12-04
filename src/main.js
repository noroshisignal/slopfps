
import * as THREE from 'https://cdn.jsdelivr.net/npm/three@0.160.1/build/three.module.js';
import initSlopSim, { PhysicsWorld } from '../crates/slop-sim/pkg/slop_sim.js';
import './style.css';

// SLOPSHOOTER: single-file, client-predicted arena FPS.
const $ = id => document.getElementById(id);
const canvas = $('view');
const PROFILE_KEY='slopshooter_profile_v1';
const defaultProfile={name:'OPERATOR',character:'vanguard',color:'#39dfff',bodySkin:'standard',selectedMap:'arena',sensitivity:.00225,sniperSensitivity:.0007,volume:75,quality:'medium',fpsLimit:0};
function loadProfile(){try{const raw=localStorage.getItem(PROFILE_KEY)||localStorage.getItem('neon_overdrive_profile_v1')||'null',v=JSON.parse(raw),out={...defaultProfile};if(v&&typeof v==='object')for(const key of Object.keys(defaultProfile))if(Object.hasOwn(v,key))out[key]=v[key];if(!['arena','jungle','city'].includes(out.selectedMap))out.selectedMap='arena';if(!['vanguard','scout','heavy','medic'].includes(out.character))out.character='vanguard';if(!Number.isFinite(out.sensitivity))out.sensitivity=defaultProfile.sensitivity;if(!Number.isFinite(out.sniperSensitivity))out.sniperSensitivity=defaultProfile.sniperSensitivity;if(!Number.isFinite(out.volume))out.volume=defaultProfile.volume;out.volume=clamp(out.volume,0,100);if(!['low','medium','high','ultra'].includes(out.quality))out.quality=defaultProfile.quality;return out;}catch{return {...defaultProfile};}}
let profile=loadProfile();
function saveProfile(){try{localStorage.setItem(PROFILE_KEY,JSON.stringify(profile));}catch(e){console.warn('Profile storage unavailable',e);}}
const CHARACTER_DEFS={vanguard:{name:'VANGUARD',label:'標準装備',speed:1,hp:100},scout:{name:'SCOUT',label:'高速偵察',speed:1.13,hp:90},heavy:{name:'HEAVY',label:'重装甲',speed:.88,hp:125},medic:{name:'MEDIC',label:'支援兵',speed:.96,hp:110}};
const COLOR_OPTIONS=['#39dfff','#ff4c9a','#b76cff','#ffb64a','#74ff9b','#ff6c59','#f5f5f5','#f4dc57'];

let selectedMap=profile.selectedMap||'arena',activeGameType='ffa',activeMap='arena',builtMap='arena',mapRoot=null;
let gamepadIndex=-1,gamepadPrev=[],padMove={x:0,y:0},padLook={x:0,y:0},padFire=false,padAim=false,lastRenderAt=0;
let renderer, scene, camera, clock;
let physicsWorld=null;
let physicsReady=false;
let running=false, loopActive=false, mode='solo', isHost=false, peer=null, conn=null, roomCode='';
let player, bots=[], obstacles=[], coverMeshes=[], tracers=[], particles=[], jumpPads=[], pickups=[], pickupMeshes=[], remoteMuzzleFx=[], shellCasings=[], impactRings=[];
let keys={}, mouseDown=false, pointerLocked=false, audioCtx=null, masterGain=null;
let lastFrame=0, accumulator=0, uiTimer=0, netTimer=0, matchTime=180, fireTimer=0, reloadTimer=0;
const WEAPONS=[
  {id:'vulcan',name:'VULCAN HYPER-MG',rpm:960,damage:34,head:68,spread:.008,pellets:1,mag:160,reserve:640,reload:1.45,range:75,auto:true},
  {id:'nova',name:'NOVA SCATTER-12',rpm:92,damage:12,head:18,spread:.075,pellets:9,mag:12,reserve:96,reload:1.85,range:34,auto:true},
  {id:'pulse',name:'PULSE RIFLE',rpm:480,damage:48,head:96,spread:.0035,pellets:1,mag:36,reserve:216,reload:1.25,range:90,auto:true},
  {id:'lynx',name:'LYNX PRECISION',rpm:54,damage:82,head:165,spread:.00035,pellets:1,mag:5,reserve:40,reload:2.15,range:150,auto:false}
];
let weaponIndex=0, weaponAmmo=[], weaponReserve=[], ammo=160, reserve=640, reloadDuration=1.45, semiFired=false, sniperAiming=false;
let kills=0, streak=0, totalDamage=0, seq=0, pingMs=0, pingSent=0;
let shieldCooldown=0, shockCooldown=0, airBrakeCooldown=0, airBrakeActive=false, airBrakeElapsed=0, airBrakeVelocity=new THREE.Vector3(), airBrakePosition=new THREE.Vector3(), overdriveTimer=0, shieldVisual=0, shockWaves=[];
let stageScale=1, platforms=[], lastSpaceTapAt=0, jetpackPending=false, jetpackBoostTimer=0, jetpackFxTimer=0, jetpackTrailTimer=0, jetpackCharges=2, jetpackCooldown=0;
let hitPulse=0, recoil=0, weaponKick=0, toastTimer=0, gameOver=false, nextBotId=1;
let shotSeq=0, lastHudKills=0;
const seenShots=new Set(), seenRemoteFx=new Set();
// Six-player star topology: host is authoritative, each guest has one WebRTC link to host.
let myId='host', nextPlayerNumber=1, worldSeq=0, lastWorldSeq=0, remotePlayers=new Map(), playerRoster=new Map(), hostConnections=new Map(), pendingPeers=new Set();
const PLAYER_LIMIT=6, playerPalette=[0x39dfff,0xff4c9a,0xb76cff,0xffb64a,0x74ff9b,0xff6c59];
let particlePool=[], footstepClock=0, ambientStarted=false, remoteAudioClock=new Map(), noiseBuffer=null, lastDamageAt=0;
const fixedDt=1/120, netHz=30, interpDelay=105;
const clockNow=()=>performance.now();
const rand=(a,b)=>a+Math.random()*(b-a);
const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
const v3=(x=0,y=0,z=0)=>new THREE.Vector3(x,y,z);

async function initializePhysics(){
  try{
    await initSlopSim();
    physicsWorld=new PhysicsWorld(49*stageScale);
    syncPhysicsGeometry();
    physicsReady=true;
    console.info('[SLOPSHOOTER] Rust/WASM simulation core ready');
    return true;
  }catch(error){
    console.error('[SLOPSHOOTER] Rust/WASM initialization failed; using JS fallback',error);
    return false;
  }
}
const physicsReadyPromise=initializePhysics();
function syncPhysicsGeometry(){
  if(!physicsWorld)return;
  physicsWorld.set_boundary(49*stageScale);
  physicsWorld.clear_geometry();
  for(const o of obstacles){
    physicsWorld.add_obstacle(o.minX,o.maxX,o.minZ,o.maxZ,Number.isFinite(o.minY)?o.minY:0,Number.isFinite(o.maxY)?o.maxY:3.3);
  }
  for(const p of platforms)physicsWorld.add_platform(p.minX,p.maxX,p.minZ,p.maxZ,p.top);
}
function moveActorWithPhysics(pos,vel,dt,r=.48,height=1.7){
  if(!physicsWorld){moveActor(pos,vel,dt,r,height);return;}
  const result=physicsWorld.move_actor(pos.x,pos.y,pos.z,vel.x,vel.y,vel.z,dt,r,height);
  pos.set(result.x,result.y,result.z);vel.set(result.vx,result.vy,result.vz);
}
function landingHeightWithPhysics(x,z,previousY,nextY,r=.48){
  return physicsWorld?physicsWorld.landing_height(x,z,previousY,nextY,r):landingHeight(x,z,previousY,nextY,r);
}
function showToast(text){$('toast').textContent=text;$('toast').classList.add('show');toastTimer=1.7;}
function feed(text){const e=document.createElement('div');e.className='feedline';e.textContent=text;$('feed').prepend(e);while($('feed').children.length>4)$('feed').lastChild.remove();setTimeout(()=>e.remove(),4500);}
function audio(){
  if(!audioCtx){try{audioCtx=new (window.AudioContext||window.webkitAudioContext)();masterGain=audioCtx.createGain();masterGain.gain.value=clamp(Number(profile.volume)/100,0,1);masterGain.connect(audioCtx.destination);}catch(e){return;}}
  if(audioCtx.state==='suspended')audioCtx.resume();
  if(!noiseBuffer){noiseBuffer=audioCtx.createBuffer(1,Math.floor(audioCtx.sampleRate*.095),audioCtx.sampleRate);const data=noiseBuffer.getChannelData(0);for(let i=0;i<data.length;i++)data[i]=(Math.random()*2-1)*Math.pow(1-i/data.length,2.2);}
  if(!ambientStarted){
    ambientStarted=true;
    const master=audioCtx.createGain();master.gain.value=.18;master.connect(masterGain||audioCtx.destination);
    const low=audioCtx.createOscillator(),lowGain=audioCtx.createGain(),lowFilter=audioCtx.createBiquadFilter();
    low.type='sine';low.frequency.value=48;lowFilter.type='lowpass';lowFilter.frequency.value=110;lowGain.gain.value=.11;
    low.connect(lowFilter);lowFilter.connect(lowGain);lowGain.connect(master);low.start();
    const pulse=audioCtx.createOscillator(),pulseGain=audioCtx.createGain();pulse.type='triangle';pulse.frequency.value=73;pulseGain.gain.value=.018;pulse.connect(pulseGain);pulseGain.connect(master);pulse.start();
  }
  loadSfxAssets();
}
const SFX_ASSET_NAMES={
  rifle:'rifle',machineGun:'machine-gun',shotgun:'shotgun',sniper:'sniper',distant:'distant',
  fleshHit:'flesh-hit',headImpact:'head-impact',metalHit:'metal-hit',wallImpact:'wall-impact',
  ricochet:'ricochet',reload:'reload',casing:'casing',explosion:'explosion',hitmarker:'hitmarker',
  jetpack:'jetpack',damageHit:'damageHit'
};
const SFX_FALLBACK_URLS={
  rifle:'https://sfxmint.com/dl/impact-gunshot-08.mp3',
  machineGun:'https://sfxmint.com/dl/automatic-gunfire-01.mp3',
  shotgun:'https://sfxmint.com/dl/shotgun-01.mp3',
  sniper:'https://sfxmint.com/dl/sniper-shot-04.mp3',
  distant:'https://sfxmint.com/dl/impact-gunshot-08.mp3',
  fleshHit:'https://sfxmint.com/dl/impact-punch-77.mp3',
  headImpact:'https://sfxmint.com/dl/stylized-bone-crack-01.mp3',
  wallImpact:'https://sfxmint.com/dl/bullet-impact-01.mp3',
  metalHit:'https://sfxmint.com/dl/bullet-impact-08.mp3',
  ricochet:'https://sfxmint.com/dl/bullet-ricochet-01.mp3',
  reload:'https://sfxmint.com/dl/mechanical-reload-08.mp3',
  casing:'https://sfxmint.com/dl/bullet-casing-01.mp3',
  explosion:'https://sfxmint.com/dl/impact-explosion-02.mp3',
  hitmarker:'https://sfxmint.com/dl/hitmarker-01.mp3'
};
const sfxBuffers=new Map();
let sfxLoadStarted=false;
async function decodeSfxResponse(response){
  if(!response?.ok)throw new Error(`SFX HTTP ${response?.status||'unavailable'}`);
  const bytes=await response.arrayBuffer();
  if(!bytes.byteLength)throw new Error('Empty audio file');
  return audioCtx.decodeAudioData(bytes);
}
async function loadSfxAssets(){
  if(sfxLoadStarted||!audioCtx)return;
  sfxLoadStarted=true;
  let manifest={assets:{}};
  try{const r=await fetch('Assets/audio/manifest.json',{cache:'no-cache'});if(r.ok)manifest=await r.json();}catch{}
  const entries=Object.entries(SFX_ASSET_NAMES);
  await Promise.all(entries.map(async([key,baseName])=>{
    if(sfxBuffers.has(key))return;
    const local=manifest.assets?.[key]?.file;
    const candidates=local?[local]:[`Assets/audio/${baseName}.mp3`,`Assets/audio/${baseName}.ogg`,`Assets/audio/${baseName}.wav`];
    for(const url of [...new Set(candidates)]){
      try{const response=await fetch(url,{cache:'force-cache'});if(!response.ok)continue;sfxBuffers.set(key,await decodeSfxResponse(response));return;}catch{}
    }
    if(SFX_FALLBACK_URLS[key]){
      try{const response=await fetch(SFX_FALLBACK_URLS[key],{mode:'cors',cache:'force-cache'});sfxBuffers.set(key,await decodeSfxResponse(response));}catch{}
    }
  }));
  console.info(`[SLOPSHOOTER] loaded ${sfxBuffers.size}/${entries.length} external SFX buffers`);
}
function playSfx(key,{volume=1,rate=1,delay=0,lowpass=0,pan=0}={}){
  const buffer=sfxBuffers.get(key);if(!audioCtx||!buffer)return false;
  try{
    const source=audioCtx.createBufferSource(),gain=audioCtx.createGain();source.buffer=buffer;source.playbackRate.value=clamp(rate,.75,1.25);
    gain.gain.setValueAtTime(Math.max(0,volume),audioCtx.currentTime+delay);
    let node=source;node.connect(gain);node=gain;
    if(lowpass>0){const filter=audioCtx.createBiquadFilter();filter.type='lowpass';filter.frequency.value=lowpass;node.connect(filter);node=filter;}
    if(audioCtx.createStereoPanner){const panner=audioCtx.createStereoPanner();panner.pan.value=clamp(pan,-1,1);node.connect(panner);node=panner;}
    node.connect(masterGain||audioCtx.destination);source.start(audioCtx.currentTime+delay);return true;
  }catch(error){console.warn('SFX playback failed:',key,error);return false;}
}

function soundShot(weapon=0,remote=false,distance=0){
  if(!audioCtx)return;
  const sniper=weapon===3;
  const distGain=remote?clamp(1-distance/95,.12,.78):1;
  const key=sniper?(remote?'distant':'sniper'):weapon===1?'shotgun':weapon===0?'machineGun':'rifle';
  const volume=remote?distGain*(sniper?1.65:1.2):(sniper?3.8:weapon===0?2.2:2.6);
  if(playSfx(key,{volume,lowpass:remote?clamp(7800-distance*65,1100,7800):0})){return;}
  const t=audioCtx.currentTime,gain=remote?.68:1,base=weapon===1?1.25:weapon===2?.82:sniper?1.9:1;
  const boom=audioCtx.createOscillator(),boomGain=audioCtx.createGain(),filter=audioCtx.createBiquadFilter();
  boom.type='sawtooth';boom.frequency.setValueAtTime(weapon===1?92:weapon===2?168:sniper?54:126,t);boom.frequency.exponentialRampToValueAtTime(weapon===1?31:sniper?24:44,t+(sniper?.34:.105));
  filter.type='lowpass';filter.frequency.setValueAtTime(weapon===1?510:sniper?1250:1050,t);filter.frequency.exponentialRampToValueAtTime(sniper?155:190,t+(sniper?.37:.11));
  boomGain.gain.setValueAtTime((sniper?.42:.15)*gain*distGain*base,t);boomGain.gain.exponentialRampToValueAtTime(.001,t+(sniper?.4:.12));
  boom.connect(filter);filter.connect(boomGain);boomGain.connect(masterGain||audioCtx.destination);boom.start(t);boom.stop(t+(sniper?.41:.125));
  const crack=audioCtx.createOscillator(),crackGain=audioCtx.createGain();crack.type='square';crack.frequency.setValueAtTime(weapon===2?1180:sniper?3400:2100,t);crack.frequency.exponentialRampToValueAtTime(sniper?430:320,t+(sniper?.12:.028));
  crackGain.gain.setValueAtTime((sniper?.14:.028)*gain*distGain,t);crackGain.gain.exponentialRampToValueAtTime(.001,t+(sniper?.14:.034));crack.connect(crackGain);crackGain.connect(masterGain||audioCtx.destination);crack.start(t);crack.stop(t+(sniper?.15:.04));
  if(sniper){const sub=audioCtx.createOscillator(),subGain=audioCtx.createGain(),subFilter=audioCtx.createBiquadFilter();sub.type='sine';sub.frequency.setValueAtTime(48,t);sub.frequency.exponentialRampToValueAtTime(25,t+.42);subFilter.type='lowpass';subFilter.frequency.value=95;subGain.gain.setValueAtTime(.24,t);subGain.gain.exponentialRampToValueAtTime(.001,t+.44);sub.connect(subFilter);subFilter.connect(subGain);subGain.connect(masterGain||audioCtx.destination);sub.start(t);sub.stop(t+.45);}
}
function soundHit(head=false,confirmed=false){if(!audioCtx)return;if(confirmed&&playSfx('hitmarker',{volume:.95}))return;if(!confirmed&&playSfx(head?'headImpact':'fleshHit',{volume:head?1.05:.9}))return;const t=audioCtx.currentTime;[head?1380:920,head?1960:620].forEach((f,i)=>{const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.type='triangle';o.frequency.setValueAtTime(f,t+i*.018);o.frequency.exponentialRampToValueAtTime(f*.48,t+.095+i*.018);g.gain.setValueAtTime(head?.075:.052,t+i*.018);g.gain.exponentialRampToValueAtTime(.001,t+.11+i*.018);o.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t+i*.018);o.stop(t+.12+i*.018);});}
function soundKill(){if(!audioCtx)return;const t=audioCtx.currentTime;[110,440,660,990,1320].forEach((f,i)=>{const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.type=i===0?'sawtooth':'sine';o.frequency.setValueAtTime(f,t+i*.035);if(i===0)o.frequency.exponentialRampToValueAtTime(42,t+.4);g.gain.setValueAtTime(i===0?.11:.045,t+i*.035);g.gain.exponentialRampToValueAtTime(.001,t+.42);o.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t+i*.035);o.stop(t+.43);});}
function soundExplosion(power=1){if(!audioCtx)return;if(playSfx('explosion',{volume:Math.min(2.4,.95*power)}))return;const t=audioCtx.currentTime;const o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='sawtooth';o.frequency.setValueAtTime(88,t);o.frequency.exponentialRampToValueAtTime(24,t+.42);f.type='lowpass';f.frequency.setValueAtTime(420,t);f.frequency.exponentialRampToValueAtTime(70,t+.4);g.gain.setValueAtTime(.19*power,t);g.gain.exponentialRampToValueAtTime(.001,t+.46);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.47);
  const n=audioCtx.createBufferSource(),buf=audioCtx.createBuffer(1,Math.floor(audioCtx.sampleRate*.28),audioCtx.sampleRate),data=buf.getChannelData(0);for(let i=0;i<data.length;i++)data[i]=(Math.random()*2-1)*(1-i/data.length);n.buffer=buf;const nf=audioCtx.createBiquadFilter(),ng=audioCtx.createGain();nf.type='lowpass';nf.frequency.value=950;ng.gain.setValueAtTime(.13*power,t);ng.gain.exponentialRampToValueAtTime(.001,t+.28);n.connect(nf);nf.connect(ng);ng.connect(masterGain||audioCtx.destination);n.start(t);
}
function soundShockwave(){if(!audioCtx)return;const t=audioCtx.currentTime;const sub=audioCtx.createOscillator(),sg=audioCtx.createGain(),sf=audioCtx.createBiquadFilter();sub.type='sine';sub.frequency.setValueAtTime(58,t);sub.frequency.exponentialRampToValueAtTime(22,t+.5);sf.type='lowpass';sf.frequency.value=115;sg.gain.setValueAtTime(.24,t);sg.gain.exponentialRampToValueAtTime(.001,t+.55);sub.connect(sf);sf.connect(sg);sg.connect(masterGain||audioCtx.destination);sub.start(t);sub.stop(t+.56);const sweep=audioCtx.createOscillator(),wg=audioCtx.createGain();sweep.type='triangle';sweep.frequency.setValueAtTime(170,t);sweep.frequency.exponentialRampToValueAtTime(42,t+.36);wg.gain.setValueAtTime(.075,t);wg.gain.exponentialRampToValueAtTime(.001,t+.38);sweep.connect(wg);wg.connect(masterGain||audioCtx.destination);sweep.start(t);sweep.stop(t+.39);soundExplosion(.72);}
function soundShield(){if(!audioCtx)return;const t=audioCtx.currentTime;[540,810,1215].forEach((f,i)=>{const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.type='sine';o.frequency.setValueAtTime(f,t+i*.045);o.frequency.exponentialRampToValueAtTime(f*1.35,t+.14+i*.045);g.gain.setValueAtTime(.065,t+i*.045);g.gain.exponentialRampToValueAtTime(.001,t+.24+i*.045);o.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t+i*.045);o.stop(t+.25+i*.045);});}
function soundJetpack(){
  if(!audioCtx)return;
  if(playSfx('jetpack',{volume:1.2})){soundLaunch();return;}
  const t=audioCtx.currentTime;
  if(noiseBuffer){
    const noise=audioCtx.createBufferSource(),filter=audioCtx.createBiquadFilter(),gain=audioCtx.createGain();
    noise.buffer=noiseBuffer;noise.loop=true;filter.type='bandpass';filter.frequency.setValueAtTime(680,t);filter.frequency.exponentialRampToValueAtTime(240,t+1.05);filter.Q.value=.72;
    gain.gain.setValueAtTime(.0001,t);gain.gain.linearRampToValueAtTime(.16,t+.055);gain.gain.exponentialRampToValueAtTime(.001,t+1.08);
    noise.connect(filter);filter.connect(gain);gain.connect(masterGain||audioCtx.destination);noise.start(t);noise.stop(t+1.1);
  }
  const thrust=audioCtx.createOscillator(),filter=audioCtx.createBiquadFilter(),gain=audioCtx.createGain();
  thrust.type='sawtooth';thrust.frequency.setValueAtTime(104,t);thrust.frequency.exponentialRampToValueAtTime(38,t+1.12);
  filter.type='lowpass';filter.frequency.setValueAtTime(390,t);filter.frequency.exponentialRampToValueAtTime(105,t+1.1);
  gain.gain.setValueAtTime(.0001,t);gain.gain.linearRampToValueAtTime(.12,t+.04);gain.gain.exponentialRampToValueAtTime(.001,t+1.12);
  thrust.connect(filter);filter.connect(gain);gain.connect(masterGain||audioCtx.destination);thrust.start(t);thrust.stop(t+1.14);
  soundLaunch();
}
function soundLaunch(){if(!audioCtx)return;const t=audioCtx.currentTime,o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='sawtooth';o.frequency.setValueAtTime(180,t);o.frequency.exponentialRampToValueAtTime(980,t+.22);f.type='highpass';f.frequency.value=220;g.gain.setValueAtTime(.075,t);g.gain.exponentialRampToValueAtTime(.001,t+.28);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.29);}
function soundHeadshot(){if(!audioCtx)return;if(playSfx('hitmarker',{volume:1.15}))return;const t=audioCtx.currentTime;const o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='sine';o.frequency.setValueAtTime(1450,t);o.frequency.exponentialRampToValueAtTime(2850,t+.075);o.frequency.exponentialRampToValueAtTime(1180,t+.24);f.type='highpass';f.frequency.value=700;g.gain.setValueAtTime(.095,t);g.gain.exponentialRampToValueAtTime(.001,t+.27);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.28);}
function soundPickup(type='ammo'){if(!audioCtx)return;const t=audioCtx.currentTime;const notes=type==='repair'?[420,630,840]:type==='shield'?[390,585,880]:type==='overdrive'?[520,780,1170]:[330,495,740];notes.forEach((f,i)=>{const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.type='sine';o.frequency.setValueAtTime(f,t+i*.045);o.frequency.exponentialRampToValueAtTime(f*1.18,t+.12+i*.045);g.gain.setValueAtTime(.045,t+i*.045);g.gain.exponentialRampToValueAtTime(.001,t+.22+i*.045);o.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t+i*.045);o.stop(t+.23+i*.045);});}
function soundSwitch(){if(!audioCtx)return;const t=audioCtx.currentTime;[0,.055,.11].forEach((d,i)=>{const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.type='square';o.frequency.setValueAtTime([740,1080,560][i],t+d);o.frequency.exponentialRampToValueAtTime(250,t+d+.045);g.gain.setValueAtTime(.025,t+d);g.gain.exponentialRampToValueAtTime(.001,t+d+.055);o.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t+d);o.stop(t+d+.06);});}
function soundDash(){if(!audioCtx)return;const t=audioCtx.currentTime,o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='sawtooth';o.frequency.setValueAtTime(95,t);o.frequency.exponentialRampToValueAtTime(520,t+.18);f.type='highpass';f.frequency.value=130;g.gain.setValueAtTime(.045,t);g.gain.exponentialRampToValueAtTime(.001,t+.21);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.22);}
function soundLand(power=1){if(!audioCtx)return;const t=audioCtx.currentTime,o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='sine';o.frequency.setValueAtTime(92,t);o.frequency.exponentialRampToValueAtTime(34,t+.13);f.type='lowpass';f.frequency.value=190;g.gain.setValueAtTime(.07*power,t);g.gain.exponentialRampToValueAtTime(.001,t+.15);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.16);}
function soundShieldImpact(){if(!audioCtx)return;const t=audioCtx.currentTime;const o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='triangle';o.frequency.setValueAtTime(960,t);o.frequency.exponentialRampToValueAtTime(170,t+.16);f.type='bandpass';f.frequency.value=720;g.gain.setValueAtTime(.085,t);g.gain.exponentialRampToValueAtTime(.001,t+.18);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.19);}
function soundDamage(){if(!audioCtx)return;if(playSfx('damageHit',{volume:.95}))return;const t=audioCtx.currentTime,o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='sawtooth';o.frequency.setValueAtTime(115,t);o.frequency.exponentialRampToValueAtTime(42,t+.19);f.type='lowpass';f.frequency.value=260;g.gain.setValueAtTime(.075,t);g.gain.exponentialRampToValueAtTime(.001,t+.2);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.21);}
function soundReload(){if(!audioCtx)return;if(playSfx('reload',{volume:1.15}))return;const t=audioCtx.currentTime;[0,.12,.34].forEach((d,i)=>{const o=audioCtx.createOscillator(),g=audioCtx.createGain();o.type='square';o.frequency.setValueAtTime([520,760,430][i],t+d);o.frequency.exponentialRampToValueAtTime(180,t+d+.055);g.gain.setValueAtTime(.028,t+d);g.gain.exponentialRampToValueAtTime(.001,t+d+.065);o.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t+d);o.stop(t+d+.07);});}
function playFootstep(){if(!audioCtx)return;const t=audioCtx.currentTime,o=audioCtx.createOscillator(),g=audioCtx.createGain(),f=audioCtx.createBiquadFilter();o.type='triangle';o.frequency.setValueAtTime(105,t);o.frequency.exponentialRampToValueAtTime(48,t+.07);f.type='lowpass';f.frequency.value=240;g.gain.setValueAtTime(.022,t);g.gain.exponentialRampToValueAtTime(.001,t+.075);o.connect(f);f.connect(g);g.connect(masterGain||audioCtx.destination);o.start(t);o.stop(t+.08);}
function soundRemoteShot(id,w){const now=clockNow(),last=remoteAudioClock.get(id)||0;if(now-last<58)return;remoteAudioClock.set(id,now);const r=remotePlayers.get(id),distance=r?.avatar?camera.position.distanceTo(r.avatar.position):38;soundShot(w,true,distance);}
function applyMasterVolume(){if(!masterGain||!audioCtx)return;const value=clamp(Number(profile.volume)/100,0,1);masterGain.gain.setTargetAtTime(value,audioCtx.currentTime,.035);}
function applyGraphicsSettings(){applyMasterVolume();if(!renderer)return;const scale=({low:.72,medium:.88,high:1,ultra:1.2})[profile.quality]||.88;renderer.setPixelRatio(Math.min((devicePixelRatio||1)*scale,1.35));renderer.shadowMap.enabled=profile.quality==='ultra';renderer.shadowMap.type=THREE.PCFSoftShadowMap;if(scene?.userData?.keyLight)scene.userData.keyLight.castShadow=profile.quality==='ultra';if(mapRoot)mapRoot.traverse(o=>{if(o.isMesh){o.castShadow=profile.quality==='ultra';o.receiveShadow=profile.quality==='ultra';}});renderer.toneMappingExposure=profile.quality==='low'?1.05:profile.quality==='ultra'?1.28:1.18;if(scene?.fog)scene.fog.density=activeMap==='jungle'?(profile.quality==='low'?.012:.018):.011;}
function initRenderer(){
  renderer=new THREE.WebGLRenderer({canvas,antialias:profile.quality!=='low',powerPreference:'high-performance',alpha:false});renderer.shadowMap.enabled=profile.quality==='ultra';
  renderer.setPixelRatio(Math.min(window.devicePixelRatio||1,1.15));renderer.setSize(innerWidth,innerHeight,false);
  renderer.outputColorSpace=THREE.SRGBColorSpace;renderer.toneMapping=THREE.ACESFilmicToneMapping;renderer.toneMappingExposure=1.18;
  scene=new THREE.Scene();scene.background=new THREE.Color(0x070b18);scene.fog=new THREE.FogExp2(0x080d1d,.011);
  camera=new THREE.PerspectiveCamera(84,innerWidth/innerHeight,.06,180);camera.rotation.order='YXZ';scene.add(camera);
  clock=new THREE.Clock();
  const hemi=new THREE.HemisphereLight(0x8ebdff,0x12172c,1.05);scene.add(hemi);
  const key=new THREE.DirectionalLight(0xd5f3ff,1.45);scene.userData.keyLight=key;key.position.set(-16,28,12);key.castShadow=profile.quality==='ultra';key.shadow.mapSize.set(1024,1024);key.shadow.camera.left=-60;key.shadow.camera.right=60;key.shadow.camera.top=60;key.shadow.camera.bottom=-60;scene.add(key);
  const p1=new THREE.PointLight(0x00dfff,55,42,2);p1.position.set(-23,8,-20);scene.add(p1);
  const p2=new THREE.PointLight(0xff168c,52,44,2);p2.position.set(22,7,20);scene.add(p2);const rim=new THREE.DirectionalLight(0x76dfff,.45);rim.position.set(8,12,-30);scene.add(rim);
  mapRoot=new THREE.Group();buildCurrentMap();scene.add(mapRoot);builtMap=selectedMap;buildWeapon();buildTracers();buildRemoteFlashPool();buildParticlePool();buildShellPool();applyGraphicsSettings();
  window.addEventListener('resize',resize);
}
function mat(color,emissive=0,rough=.75,metal=.12){return new THREE.MeshStandardMaterial({color,emissive,emissiveIntensity:emissive?1.6:0,roughness:rough,metalness:metal});}
function addBox(x,y,z,w,h,d,material,collide=true){const mesh=new THREE.Mesh(new THREE.BoxGeometry(w,h,d),material);mesh.position.set(x,y,z);mesh.castShadow=profile.quality==='ultra';mesh.receiveShadow=profile.quality==='ultra';(mapRoot||scene).add(mesh);if(collide){const bounds={minX:x-w/2,maxX:x+w/2,minZ:z-d/2,maxZ:z+d/2,minY:y-h/2,maxY:y+h/2};obstacles.push(bounds);if(h>=1.2)platforms.push({minX:bounds.minX,maxX:bounds.maxX,minZ:bounds.minZ,maxZ:bounds.maxZ,top:bounds.maxY});coverMeshes.push(mesh);}return mesh;}
function getStageScale(){return 2;}
function applyStageScale(){
  // All remaining stages are FPS arenas and use the same 2x footprint.
  stageScale=getStageScale();
  if(stageScale===1)return;
  mapRoot.scale.set(stageScale,1,stageScale);
  for(const box of obstacles){box.minX*=stageScale;box.maxX*=stageScale;box.minZ*=stageScale;box.maxZ*=stageScale;}
  for(const surface of platforms){surface.minX*=stageScale;surface.maxX*=stageScale;surface.minZ*=stageScale;surface.maxZ*=stageScale;}
  for(const pad of jumpPads){pad.x*=stageScale;pad.z*=stageScale;}
  for(const pickup of pickups){pickup.x*=stageScale;pickup.z*=stageScale;}
}
function buildArenaBoundary(){
  const glass=new THREE.MeshBasicMaterial({color:0x54eaff,transparent:true,opacity:.075,side:THREE.DoubleSide,depthWrite:false});
  const glow=new THREE.MeshBasicMaterial({color:0x54eaff,transparent:true,opacity:.42});
  const wallHeight=44,edge=49;
  const panels=[
    [new THREE.BoxGeometry(98,wallHeight,.22),0,wallHeight/2,-edge],
    [new THREE.BoxGeometry(98,wallHeight,.22),0,wallHeight/2,edge],
    [new THREE.BoxGeometry(.22,wallHeight,98),-edge,wallHeight/2,0],
    [new THREE.BoxGeometry(.22,wallHeight,98),edge,wallHeight/2,0]
  ];
  for(const [geometry,x,y,z] of panels){const mesh=new THREE.Mesh(geometry,glass);mesh.position.set(x,y,z);mapRoot.add(mesh);}
  for(const sign of [-1,1]){
    const northSouth=new THREE.Mesh(new THREE.BoxGeometry(98,.1,.16),glow);northSouth.position.set(0,wallHeight,sign*edge);mapRoot.add(northSouth);
    const eastWest=new THREE.Mesh(new THREE.BoxGeometry(.16,.1,98),glow);eastWest.position.set(sign*edge,wallHeight,0);mapRoot.add(eastWest);
  }
}
function buildCurrentMap(){
  obstacles=[];platforms=[];coverMeshes=[];jumpPads=[];pickups=[];pickupMeshes=[];
  if(selectedMap==='jungle')buildJungle();else if(selectedMap==='city')buildCity();else buildArena();
  buildArenaBoundary();applyStageScale();syncPhysicsGeometry();
}
function rebuildCurrentMap(){if(!scene)return;if(mapRoot){scene.remove(mapRoot);disposeActor(mapRoot);}mapRoot=new THREE.Group();buildCurrentMap();scene.add(mapRoot);}
function addTree(x,z,scale=1){
  const g=new THREE.Group();g.position.set(x,0,z);const trunk=new THREE.Mesh(new THREE.CylinderGeometry(.22*scale,.42*scale,3.3*scale,7),mat(0x57402b,0x24170c,.95));trunk.position.y=1.65*scale;g.add(trunk);
  for(let i=0;i<5;i++){const leaf=new THREE.Mesh(new THREE.IcosahedronGeometry((1.05+Math.random()*.25)*scale,1),mat(i%2?0x285b39:0x377648,0x102a14,.94));leaf.position.set(rand(-.65,.65)*scale,3.05*scale+rand(-.3,.8)*scale,rand(-.65,.65)*scale);leaf.scale.set(1.25,.78,1);g.add(leaf);}
  mapRoot.add(g);obstacles.push({minX:x-.48*scale,maxX:x+.48*scale,minZ:z-.48*scale,maxZ:z+.48*scale,minY:0,maxY:3.3*scale});coverMeshes.push(g);return g;
}
function buildJungle(){
  scene.background.setHex(0x102b27);scene.fog.color.setHex(0x173b31);scene.fog.density=.018;
  const ground=new THREE.Mesh(new THREE.PlaneGeometry(112,112),mat(0x315d38,0x102718,.98));ground.rotation.x=-Math.PI/2;ground.position.y=-.12;mapRoot.add(ground);
  const path=new THREE.Mesh(new THREE.PlaneGeometry(17,112),mat(0x98734c,0x392819,.95));path.rotation.x=-Math.PI/2;path.position.y=-.07;mapRoot.add(path);
  const river=new THREE.Mesh(new THREE.PlaneGeometry(13,112),new THREE.MeshStandardMaterial({color:0x1c8f9b,emissive:0x064653,roughness:.18,metalness:.45,transparent:true,opacity:.88}));river.rotation.x=-Math.PI/2;river.position.set(23,-.06,0);mapRoot.add(river);
  const rock=mat(0x53634b,0x17251a,.95),ruin=mat(0x726d55,0x29291c,.92),wood=mat(0x543b27,0x1c1008,.96);
  // Jungle ruins and waist-high cover, leaving six safe spawn lanes.
  [[-22,-24,10,4,5],[22,-24,8,5,5],[-22,24,9,4,5],[22,24,9,4,5],[-38,0,4,7,12],[38,0,4,7,12],[-7,-35,9,3,3],[7,35,9,3,3]].forEach((v,i)=>addBox(v[0],v[3]/2,v[1],v[2],v[3],v[4],i%2?rock:ruin));
  for(let i=0;i<44;i++){let x=rand(-47,47),z=rand(-47,47);if(Math.abs(x)<13&&Math.abs(z)<14)continue;if(Math.abs(x-23)<9)continue;addTree(x,z,rand(.78,1.35));}
  for(let x of [-5,5]){const bridge=addBox(x,.48,0,3.2,.7,18,wood,false);bridge.rotation.y=.02;}
  // Ancient stone arches as silhouettes.
  for(const x of [-34,34]){addBox(x,3,0,1.5,6,1.5,ruin,false);addBox(x,6,0,8,1.2,1.5,ruin,false);}
  for(let i=0;i<9;i++){const f=new THREE.Mesh(new THREE.ConeGeometry(.55,rand(1.4,2.5),5),mat(0x7f9b51,0x243812,.9));f.position.set(rand(-44,44),.7,rand(-44,44));mapRoot.add(f);}
  jumpPads=[];addJumpPad(-43,-39,-Math.PI/4,0xb7ff58);addJumpPad(43,-39,Math.PI/4,0x57f4d0);addJumpPad(-43,39,Math.PI/4,0xffcf65);addJumpPad(43,39,-Math.PI/4,0xb7ff58);
  buildPickups();
}
function buildCity(){
  scene.background.setHex(0x0a1020);scene.fog.color.setHex(0x101c2d);scene.fog.density=.012;
  const ground=new THREE.Mesh(new THREE.PlaneGeometry(112,112),mat(0x202b39,0x080f19,.86,.35));ground.rotation.x=-Math.PI/2;ground.position.y=-.1;mapRoot.add(ground);
  const road=mat(0x101722,0x03070d,.74,.45),building=[mat(0x27354a,0x081b2c,.42,.55),mat(0x3a2c4a,0x230b28,.42,.5),mat(0x30443e,0x102b1c,.5,.44)];
  for(let i=-2;i<=2;i++){const x=i*19;addBox(x,5,-36,11,10,14,building[(i+2)%3]);addBox(x,7,36,12,14,15,building[(i+4)%3]);}
  addBox(-35,.12,0,17,.22,112,road,false);addBox(35,.12,0,17,.22,112,road,false);addBox(0,.12,0,14,.22,112,road,false);
  for(let i=0;i<12;i++){const x=rand(-45,45),z=rand(-45,45);if(Math.abs(x)<12||Math.abs(z)<14)continue;addBox(x,rand(3,7),z,rand(5,9),rand(6,14),rand(5,9),building[i%3]);}
  for(let i=0;i<10;i++){const lamp=new THREE.Group();lamp.position.set(i%2? -15:15,0,-42+i*9);const pole=new THREE.Mesh(new THREE.CylinderGeometry(.08,.12,5,6),mat(0x4c6476,0x102a42,.35,.8));pole.position.y=2.5;lamp.add(pole);const bulb=new THREE.PointLight(i%2?0x52eaff:0xff65bc,5,11,2);bulb.position.y=5;lamp.add(bulb);mapRoot.add(lamp);}
  jumpPads=[];addJumpPad(-43,-42,-Math.PI/4,0x57eaff);addJumpPad(43,42,Math.PI/4,0xff64a6);buildPickups();
}
function buildArena(){
  obstacles=[];coverMeshes=[];jumpPads=[];
  scene.background.setHex(0x070b18);scene.fog.color.setHex(0x080d1d);scene.fog.density=.011;
  const floor=new THREE.Mesh(new THREE.PlaneGeometry(110,110),mat(0x101a2b,0x071020,.88,.25));floor.rotation.x=-Math.PI/2;floor.position.y=-.08;mapRoot.add(floor);
  const grid=new THREE.GridHelper(110,55,0x1c8da7,0x16314a);grid.position.y=-.055;grid.material.transparent=true;grid.material.opacity=.3;mapRoot.add(grid);
  const wall=mat(0x121f35,0x071d34,.52,.45), trimC=new THREE.MeshBasicMaterial({color:0x38eaff}), trimP=new THREE.MeshBasicMaterial({color:0xff2b9b});
  addBox(0,3,-52,108,6,2,wall);addBox(0,3,52,108,6,2,wall);addBox(-52,3,0,2,6,108,wall);addBox(52,3,0,2,6,108,wall);
  for(let i=-4;i<=4;i++){
    const x=i*10;const pillarMat=mat(i%2?0x17263a:0x251932,i%2?0x062c4a:0x390c2b,.45,.45);
    addBox(x,2.5,0,2.5,5,2.5,pillarMat);
    const bar1=addBox(x,5.05,0,2.7,.12,2.7,i%2?trimC:trimP,false);
    addBox(x,0.08,0,3,.12,3,mat(0x0a1829,0x061f3d),false);
  }
  // Cover islands create sightline breaks without filling the map.
  const crate=mat(0x26374d,0x071a2c,.62,.42), crate2=mat(0x3a2443,0x260a24,.58,.3);
  [[-18,0,-18,7,3,5],[18,0,-18,7,3,5],[-18,0,18,7,3,5],[18,0,18,7,3,5],[-3,0,-28,12,2.4,3],[3,0,28,12,2.4,3],[-30,0,3,3,2.5,13],[30,0,-3,3,2.5,13]].forEach((a,i)=>addBox(a[0],a[4]/2,a[2],a[3],a[4],a[5],i%2?crate2:crate));
  // Low waist-high blocks in the side lanes.
  [[-34,0,-25],[34,0,-25],[-34,0,25],[34,0,25],[-8,0,-8],[8,0,8],[-8,0,8],[8,0,-8]].forEach((p,i)=>addBox(p[0],.85,p[2],3.2,1.7,3.2,i%2?crate:crate2));
  // Rooftop structures: their roofs are registered as walkable surfaces for jetpack landings.
  const tower=mat(0x26384d,0x0b3550,.42,.62),towerGlass=new THREE.MeshBasicMaterial({color:0x59eaff,transparent:true,opacity:.72});
  for(const [x,z] of [[-29,-28],[29,-28],[-29,28],[29,28]]){
    addBox(x,4.5,z,10,9,10,tower);
    for(const side of [-1,1]){
      const windowBand=new THREE.Mesh(new THREE.BoxGeometry(10.05,.34,.055),towerGlass);windowBand.position.set(x,4.4,z+side*5.03);mapRoot.add(windowBand);
      const sideBand=new THREE.Mesh(new THREE.BoxGeometry(.055,.34,10.05),towerGlass);sideBand.position.set(x+side*5.03,4.4,z);mapRoot.add(sideBand);
    }
    const roofMark=new THREE.Mesh(new THREE.BoxGeometry(3.2,.08,3.2),new THREE.MeshBasicMaterial({color:0x7dffbd}));roofMark.position.set(x,9.06,z);mapRoot.add(roofMark);
  }
  // Neon perimeter strips and pylons.
  for(let s=-1;s<=1;s+=2){const line=new THREE.Mesh(new THREE.BoxGeometry(100,.07,.12),trimC);line.position.set(0,.12,s*49);mapRoot.add(line);const side=new THREE.Mesh(new THREE.BoxGeometry(.12,.07,100),trimP);side.position.set(s*49,.12,0);mapRoot.add(side);}
  for(let i=0;i<16;i++){const a=i*Math.PI/8,x=Math.cos(a)*45,z=Math.sin(a)*45;const c=new THREE.Mesh(new THREE.CylinderGeometry(.22,.36,7,6),mat(i%2?0x16394b:0x3a1638,i%2?0x00dfff:0xff168c));c.position.set(x,3.5,z);mapRoot.add(c);}
  // High-visibility launch pads: four corner launch lanes and one far-side kicker.
  jumpPads=[];
  addJumpPad(-39,-37,-3*Math.PI/4,0x43efff);
  addJumpPad(39,-37,3*Math.PI/4,0xff4aa8);
  addJumpPad(-39,37,-Math.PI/4,0xff4aa8);
  addJumpPad(39,37,Math.PI/4,0x43efff);
  addJumpPad(0,-42,Math.PI,0xb7ff58);
  buildPickups();
}
function addJumpPad(x,z,yaw,color){
  const group=new THREE.Group();group.position.set(x,.04,z);group.rotation.y=yaw;
  const frame=mat(0x14243a,0x062e46,.38,.68);
  const top=mat(0x203e55,color,.28,.52);
  const rampAngle=.14;
  const base=new THREE.Mesh(new THREE.BoxGeometry(6.2,.42,8.2),frame);base.position.y=.4;base.rotation.x=rampAngle;group.add(base);
  const deck=new THREE.Mesh(new THREE.BoxGeometry(5.7,.09,7.7),top);deck.position.y=.65;deck.rotation.x=rampAngle;group.add(deck);
  const edgeMat=new THREE.MeshBasicMaterial({color,transparent:true,opacity:.95});
  for(const xSide of [-1,1]){const rail=new THREE.Mesh(new THREE.BoxGeometry(.09,.12,7.35),edgeMat);rail.position.set(xSide*2.78,.72,0);rail.rotation.x=rampAngle;group.add(rail);}
  for(let i=0;i<3;i++){
    const zPos=1.7-i*1.65;
    for(const side of [-1,1]){const arrow=new THREE.Mesh(new THREE.BoxGeometry(1.18,.075,.16),edgeMat);arrow.position.set(side*.43,.77-Math.sin(rampAngle)*zPos,zPos);arrow.rotation.set(rampAngle,side*.62,0);group.add(arrow);}
  }
  const ring=new THREE.Mesh(new THREE.TorusGeometry(2.05,.055,6,32),edgeMat);ring.rotation.x=-Math.PI/2;ring.position.y=.77;group.add(ring);
  (mapRoot||scene).add(group);jumpPads.push({x,z,yaw,group,color,ring});
}
function buildPickups(){
  pickups=[];pickupMeshes=[];
  const defs=activeMap==='jungle'?[[-29,-10,'ammo',0x55efff],[29,10,'ammo',0x55efff],[-12,30,'overdrive',0xc8ff59],[12,-30,'overdrive',0xc8ff59],[-40,0,'shield',0xff4ca5],[40,0,'shield',0xff4ca5],[-28,32,'repair',0x62ffb8],[28,-32,'repair',0x62ffb8]]:[[-27,-8,'ammo',0x55efff], [27,8,'ammo',0x55efff], [-8,27,'overdrive',0xc8ff59], [8,-27,'overdrive',0xc8ff59], [-37,0,'shield',0xff4ca5], [37,0,'shield',0xff4ca5], [-22,30,'repair',0x62ffb8], [22,-30,'repair',0x62ffb8]];
  for(const [x,z,type,color] of defs){
    const g=new THREE.Group();g.position.set(x,.8,z);
    const core=new THREE.Mesh(new THREE.OctahedronGeometry(.48,1),new THREE.MeshStandardMaterial({color,emissive:color,emissiveIntensity:2.1,metalness:.25,roughness:.25}));g.add(core);
    const ring=new THREE.Mesh(new THREE.TorusGeometry(.72,.045,7,28),new THREE.MeshBasicMaterial({color,transparent:true,opacity:.9}));ring.rotation.x=Math.PI/2;g.add(ring);
    const beam=new THREE.Mesh(new THREE.CylinderGeometry(.09,.34,2.8,8,1,true),new THREE.MeshBasicMaterial({color,transparent:true,opacity:.12,side:THREE.DoubleSide}));beam.position.y=.2;g.add(beam);
    (mapRoot||scene).add(g);pickups.push({x,z,type,group:g,core,ring,active:true,respawn:0});pickupMeshes.push(g);
  }
}
function updatePickups(dt){
  for(const p of pickups){p.group.rotation.y+=dt*1.2;p.core.rotation.x+=dt*.8;p.ring.rotation.z+=dt*.6;if(!p.active){p.respawn-=dt;if(p.respawn<=0){p.active=true;p.group.visible=true;}continue;}
    if(Math.hypot(player.pos.x-p.x,player.pos.z-p.z)<1.8&&player.pos.y<2.2){
      soundPickup(p.type);if(p.type==='ammo'){reserve=Math.min(1200,reserve+120);ammo=Math.min(WEAPONS[weaponIndex].mag,ammo+Math.ceil(WEAPONS[weaponIndex].mag*.35));showToast('AMMO CACHE +120');}
      else if(p.type==='overdrive'){overdriveTimer=Math.max(overdriveTimer,7);if(mode==='online'){if(isHost){const row=playerRoster.get(myId);if(row)row.overdrive=7;}else if(conn?.open)conn.send({t:'ability',a:'overdrive'});}showToast('OVERDRIVE // 7 SEC');}
      else if(p.type==='shield'){shieldVisual=Math.max(shieldVisual,5);activateShield(true);}
      else if(p.type==='repair'){if(mode==='solo'){player.hp=Math.min(100,player.hp+38);showToast('REPAIR CELL +38 HP');}else if(isHost){const row=playerRoster.get(myId);if(row)row.hp=Math.min(100,row.hp+35);player.hp=row?.hp??player.hp;broadcastWorld();showToast('REPAIR CELL +35 HP');}else if(conn?.open){conn.send({t:'ability',a:'repair'});showToast('REPAIR REQUEST');}}
      p.active=false;p.respawn=18;p.group.visible=false;updateWeaponHud();
    }
  }
}
function buildWeapon(){
  const group=new THREE.Group();camera.add(group);group.position.set(.34,-.31,-.66);group.rotation.set(-.04,-.08,0);camera.userData.weapon=group;
  const dark=mat(0x172337,0x071c2b,.34,.75), steel=mat(0x4b627a,0x102236,.24,.8), glow=new THREE.MeshBasicMaterial({color:0x59f5ff}), pink=new THREE.MeshBasicMaterial({color:0xff398e});
  const body=new THREE.Mesh(new THREE.BoxGeometry(.24,.19,.74),dark);body.position.set(0,0,-.12);group.add(body);
  const top=new THREE.Mesh(new THREE.BoxGeometry(.14,.08,.46),steel);top.position.set(0,.13,-.1);group.add(top);
  const barrel=new THREE.Mesh(new THREE.CylinderGeometry(.052,.052,.63,10),steel);barrel.rotation.x=Math.PI/2;barrel.position.set(0,.005,-.69);group.add(barrel);
  const muzzle=new THREE.Mesh(new THREE.CylinderGeometry(.086,.07,.09,10),dark);muzzle.rotation.x=Math.PI/2;muzzle.position.set(0,.005,-1.01);group.add(muzzle);
  const grip=new THREE.Mesh(new THREE.BoxGeometry(.12,.25,.17),dark);grip.position.set(0,-.19,.04);grip.rotation.x=-.18;group.add(grip);
  const side=new THREE.Mesh(new THREE.BoxGeometry(.025,.055,.48),glow);side.position.set(.13,.03,-.12);group.add(side);
  const stripe=new THREE.Mesh(new THREE.BoxGeometry(.025,.04,.26),pink);stripe.position.set(-.13,.035,-.15);group.add(stripe);
  const sniperKit=new THREE.Group();sniperKit.visible=false;group.add(sniperKit);
  const longBarrel=new THREE.Mesh(new THREE.CylinderGeometry(.032,.052,1.04,12),steel);longBarrel.rotation.x=Math.PI/2;longBarrel.position.set(0,.005,-1.14);sniperKit.add(longBarrel);
  const scopeMount=new THREE.Mesh(new THREE.BoxGeometry(.13,.09,.34),dark);scopeMount.position.set(0,.205,-.17);sniperKit.add(scopeMount);
  const scopeTube=new THREE.Mesh(new THREE.CylinderGeometry(.075,.075,.43,14),steel);scopeTube.rotation.x=Math.PI/2;scopeTube.position.set(0,.285,-.2);sniperKit.add(scopeTube);
  const scopeLens=new THREE.Mesh(new THREE.CylinderGeometry(.065,.065,.012,14),new THREE.MeshBasicMaterial({color:0x8ceaff}));scopeLens.rotation.x=Math.PI/2;scopeLens.position.set(0,.285,-.425);sniperKit.add(scopeLens);
  const scopeRing=new THREE.Mesh(new THREE.TorusGeometry(.078,.012,6,20),glow);scopeRing.position.set(0,.285,-.435);sniperKit.add(scopeRing);
  camera.userData.weaponParts={sniperKit,side,stripe};
  // Layered, forward-pointing muzzle flame. All parts stay below/aside from the crosshair.
  const fxGroup=new THREE.Group();fxGroup.position.set(0,.005,-1.08);fxGroup.visible=false;group.add(fxGroup);
  const makeFx=(geometry,color,position,rotation)=>{const mesh=new THREE.Mesh(geometry,new THREE.MeshBasicMaterial({color,transparent:true,opacity:0,blending:THREE.AdditiveBlending,depthWrite:false,side:THREE.DoubleSide}));mesh.position.copy(position);mesh.rotation.set(rotation.x,rotation.y,rotation.z);fxGroup.add(mesh);return mesh;};
  const flame=makeFx(new THREE.ConeGeometry(.075,.34,7),0x63efff,v3(0,0,-.12),v3(-Math.PI/2,0,0));
  const core=makeFx(new THREE.ConeGeometry(.038,.25,6),0xfff2c4,v3(0,0,-.20),v3(-Math.PI/2,0,0));
  const wingA=makeFx(new THREE.BoxGeometry(.24,.018,.025),0xffb85a,v3(0,.055,-.08),v3(0,0,.32));
  const wingB=makeFx(new THREE.BoxGeometry(.24,.018,.025),0xffb85a,v3(0,-.055,-.08),v3(0,0,-.32));
  const ring=makeFx(new THREE.TorusGeometry(.085,.012,5,18),0x8cfaff,v3(0,0,.025),v3(0,0,0));
  const light=new THREE.PointLight(0x66efff,0,3,2);light.position.set(0,0,-.15);fxGroup.add(light);
  camera.userData.localMuzzleFx={group:fxGroup,parts:[flame,core,wingA,wingB,ring],light,life:0,max:.082};
}
function buildTracers(){for(let i=0;i<22;i++){const geom=new THREE.BufferGeometry();geom.setAttribute('position',new THREE.Float32BufferAttribute(6,3));const line=new THREE.Line(geom,new THREE.LineBasicMaterial({color:0x77f7ff,transparent:true,opacity:.9}));line.visible=false;line.frustumCulled=false;scene.add(line);tracers.push({line,life:0});}}
function buildRemoteFlashPool(){
  remoteMuzzleFx=[];
  for(let i=0;i<14;i++){
    const g=new THREE.Group();g.visible=false;
    // No spherical core: a slim directional flame and cross-shaped spark keep targets visible.
    const flare=new THREE.Mesh(new THREE.ConeGeometry(.052,.24,6),new THREE.MeshBasicMaterial({color:0xffc16a,transparent:true,opacity:0,blending:THREE.AdditiveBlending,depthWrite:false,side:THREE.DoubleSide}));flare.rotation.x=Math.PI/2;flare.position.z=.12;g.add(flare);
    const wide=new THREE.Mesh(new THREE.ConeGeometry(.09,.35,6),new THREE.MeshBasicMaterial({color:0xffdf9c,transparent:true,opacity:0,blending:THREE.AdditiveBlending,depthWrite:false,side:THREE.DoubleSide}));wide.rotation.x=Math.PI/2;wide.position.z=.19;g.add(wide);
    const rayMat=new THREE.MeshBasicMaterial({color:0xffe6a0,transparent:true,opacity:0,blending:THREE.AdditiveBlending,depthWrite:false});
    const rayX=new THREE.Mesh(new THREE.BoxGeometry(.29,.016,.02),rayMat);g.add(rayX);
    const rayY=new THREE.Mesh(new THREE.BoxGeometry(.016,.29,.02),rayMat);g.add(rayY);
    const light=new THREE.PointLight(0xffc16a,0,2.8,2);g.add(light);
    scene.add(g);remoteMuzzleFx.push({group:g,flare,wide,rayX,rayY,light,life:0,max:.095});
  }
}
function buildShellPool(){
  shellCasings=[];const geometry=new THREE.CylinderGeometry(.026,.026,.105,7),material=new THREE.MeshStandardMaterial({color:0xd49a42,metalness:.82,roughness:.28});
  for(let i=0;i<12;i++){const mesh=new THREE.Mesh(geometry,material);mesh.visible=false;scene.add(mesh);shellCasings.push({mesh,vel:v3(),life:0,max:1.15,spin:v3()});}
}
function spawnShellCasing(w=0){
  if(!camera||!player)return;const shell=shellCasings.find(x=>x.life<=0);if(!shell)return;const pos=camera.localToWorld(v3(.57,-.23,-.86));const right=getRight(player.yaw);shell.mesh.position.copy(pos);shell.mesh.rotation.set(rand(0,Math.PI),rand(0,Math.PI),rand(0,Math.PI));shell.mesh.scale.setScalar(w===1?1.32:w===2?.82:w===3?1.18:1);shell.vel.copy(right).multiplyScalar(rand(2.8,4.2)).add(v3(rand(-.6,.6),rand(2.1,3.3),rand(-.6,.6))).addScaledVector(player.vel,.12);shell.spin.set(rand(-16,16),rand(-18,18),rand(-20,20));shell.life=shell.max; shell.mesh.visible=true;
}
function tracer(a,b,color=0x6af7ff,life=.055,opacity=.78){let t=tracers.find(x=>x.life<=0);if(!t)t=tracers[0];t.life=life;t.line.visible=true;t.line.material.color.setHex(color);t.line.material.opacity=opacity;const p=t.line.geometry.getAttribute('position');p.setXYZ(0,a.x,a.y,a.z);p.setXYZ(1,b.x,b.y,b.z);p.needsUpdate=true;}

function buildParticlePool(){
  particlePool=[];const geom=new THREE.OctahedronGeometry(.07,0);
  for(let i=0;i<120;i++){const material=new THREE.MeshBasicMaterial({color:0xffffff,transparent:true,opacity:0,blending:THREE.AdditiveBlending,depthWrite:false});const mesh=new THREE.Mesh(geom,material);mesh.visible=false;scene.add(mesh);particlePool.push({mesh,vel:v3(),life:0,max:.5,drag:1});}
}
function spawnBurst(pos,color=0x66efff,count=18,power=7){
  for(let i=0;i<count;i++){let p=particlePool.find(x=>x.life<=0);if(!p)p=particlePool.reduce((a,b)=>a.life<b.life?a:b);const dir=v3(rand(-1,1),rand(-.1,1.2),rand(-1,1)).normalize();p.mesh.position.copy(pos);p.mesh.material.color.setHex(color);p.mesh.material.opacity=rand(.72,1);p.mesh.scale.setScalar(rand(.55,1.7));p.vel.copy(dir).multiplyScalar(rand(power*.25,power));p.life=p.max=rand(.2,.62);p.drag=rand(.88,.97);p.mesh.visible=true;}
}
function shockwaveFx(pos,color=0x54edff){
  for(let i=0;i<5;i++){const mesh=new THREE.Mesh(new THREE.TorusGeometry(1,.09-i*.012,7,64),new THREE.MeshBasicMaterial({color,transparent:true,opacity:.94-i*.13,blending:THREE.AdditiveBlending,depthWrite:false}));mesh.rotation.x=Math.PI/2;mesh.position.copy(pos);mesh.position.y+=.16+i*.105;scene.add(mesh);shockWaves.push({mesh,life:-i*.045,max:.72+i*.045});}
  spawnBurst(v3(pos.x,pos.y+.5,pos.z),color,76,19);soundShockwave();
}
function weaponImpactFx(pos,w=0,head=false){
  const color=head?0xffe17a:(w===1?0xffa347:w===2?0x9c9bff:w===3?0xb18aff:0x66efff);
  spawnBurst(pos,color,head?26:w===1?18:w===2?22:w===3?30:12,head?9:w===1?7:w===2?8:w===3?11:5);
  for(let i=0;i<(w===1?5:w===3?6:3);i++){const d=v3(rand(-1,1),rand(-.35,1),rand(-1,1)).normalize();tracer(pos,pos.clone().addScaledVector(d,rand(.5,w===3?2.8:1.8)),color,.075,.9);}
  if(w===2||w===3){const ring=new THREE.Mesh(new THREE.TorusGeometry(w===3?.42:.22,.018,5,28),new THREE.MeshBasicMaterial({color,transparent:true,opacity:.9,blending:THREE.AdditiveBlending,depthWrite:false}));ring.position.copy(pos);ring.quaternion.setFromUnitVectors(v3(0,0,1),camera.getWorldDirection(v3()).negate());scene.add(ring);impactRings.push({mesh:ring,life:0,max:w===3?.42:.28});}
}
function resize(){if(!renderer)return;applyGraphicsSettings();renderer.setSize(innerWidth,innerHeight,false);camera.aspect=innerWidth/innerHeight;camera.updateProjectionMatrix();}

function makeActor(color=0xff4b8f,accent=0x69f4ff,character='vanguard',skin='standard'){
  const g=new THREE.Group();
  const skinColor=skin==='urban'?0x858c91:skin==='jungle'?0x4f7048:skin==='carbon'?0x343b46:color;
  const armor=mat(skinColor,skinColor,.46,.32),dark=mat(0x121a2b,0x071525,.5,.42),metal=mat(0x52677d,0x15283b,.34,.72);
  const accentMat=new THREE.MeshStandardMaterial({color:accent,emissive:accent,emissiveIntensity:1.15,metalness:.35,roughness:.3});
  const visorMat=new THREE.MeshBasicMaterial({color:accent});
  const heavy=character==='heavy',scout=character==='scout';
  const torso=new THREE.Group();torso.position.y=1.08;g.add(torso);
  const chest=new THREE.Mesh(new THREE.CapsuleGeometry(heavy?.42:.34,heavy?.56:.62,5,10),armor);chest.position.y=.02;torso.add(chest);
  const vest=new THREE.Mesh(new THREE.BoxGeometry(heavy?.84:.68,.54,.39),dark);vest.position.set(0,.02,.08);torso.add(vest);
  const chestPlate=new THREE.Mesh(new THREE.BoxGeometry(heavy?.62:.49,.3,.045),metal);chestPlate.position.set(0,.07,.29);torso.add(chestPlate);
  const insignia=new THREE.Mesh(new THREE.BoxGeometry(.22,.055,.025),accentMat);insignia.position.set(0,.12,.32);torso.add(insignia);
  const belt=new THREE.Mesh(new THREE.BoxGeometry(.68,.15,.4),dark);belt.position.y=-.35;torso.add(belt);
  const backpack=new THREE.Mesh(new THREE.BoxGeometry(heavy?.68:.46,.62,.28),dark);backpack.position.set(0,.02,-.31);torso.add(backpack);
  for(const side of [-1,1]){
    const pouch=new THREE.Mesh(new THREE.BoxGeometry(.17,.21,.2),metal);pouch.position.set(side*.31,-.32,.11);torso.add(pouch);
    const shoulder=new THREE.Mesh(new THREE.SphereGeometry(heavy?.25:.19,12,10),armor);shoulder.position.set(side*(heavy?.48:.41),.28,.02);torso.add(shoulder);
    const shoulderMark=new THREE.Mesh(new THREE.BoxGeometry(.16,.07,.23),accentMat);shoulderMark.position.set(side*(heavy?.48:.41),.28,.12);torso.add(shoulderMark);
  }
  const neck=new THREE.Mesh(new THREE.CylinderGeometry(.12,.14,.18,9),dark);neck.position.y=.43;torso.add(neck);
  const headRig=new THREE.Group();headRig.position.y=.59;torso.add(headRig);
  const head=new THREE.Mesh(new THREE.SphereGeometry(.235,14,12),mat(0x26364b,0x0b1829,.36,.48));head.scale.set(.92,1.08,.9);headRig.add(head);
  const helmet=new THREE.Mesh(new THREE.SphereGeometry(.27,14,10),dark);helmet.position.y=.075;helmet.scale.set(1.08,.72,1.03);headRig.add(helmet);
  const brow=new THREE.Mesh(new THREE.BoxGeometry(.44,.07,.2),metal);brow.position.set(0,.105,.08);headRig.add(brow);
  const visor=new THREE.Mesh(new THREE.BoxGeometry(scout?.43:.37,.115,.045),visorMat);visor.position.set(0,.005,.215);headRig.add(visor);
  const earL=new THREE.Mesh(new THREE.BoxGeometry(.08,.16,.15),metal),earR=earL.clone();earL.position.set(-.24,.01,0);earR.position.set(.24,.01,0);headRig.add(earL,earR);
  const leftArm=new THREE.Group(),rightArm=new THREE.Group();leftArm.position.set(-.43,1.36,.05);rightArm.position.set(.43,1.36,.05);g.add(leftArm,rightArm);
  for(const [side,arm] of [[-1,leftArm],[1,rightArm]]){
    const upper=new THREE.Mesh(new THREE.CapsuleGeometry(.115,.35,4,8),armor);upper.position.y=-.22;arm.add(upper);
    const elbow=new THREE.Mesh(new THREE.SphereGeometry(.115,9,8),metal);elbow.position.y=-.43;arm.add(elbow);
    const forearm=new THREE.Mesh(new THREE.CapsuleGeometry(.095,.34,4,8),dark);forearm.position.y=-.62;arm.add(forearm);
    const bracer=new THREE.Mesh(new THREE.BoxGeometry(.19,.19,.22),metal);bracer.position.set(0,-.63,.06);arm.add(bracer);
    const glove=new THREE.Mesh(new THREE.SphereGeometry(.105,9,8),mat(0x111927,0,.55,.35));glove.position.set(0,-.84,.075);arm.add(glove);
    if(side===1){const wrist=new THREE.Mesh(new THREE.BoxGeometry(.13,.055,.13),accentMat);wrist.position.set(0,-.58,.13);arm.add(wrist);}
  }
  const leftLeg=new THREE.Group(),rightLeg=new THREE.Group();leftLeg.position.set(-.2,1,0);rightLeg.position.set(.2,1,0);g.add(leftLeg,rightLeg);
  for(const [side,leg] of [[-1,leftLeg],[1,rightLeg]]){
    const thigh=new THREE.Mesh(new THREE.CapsuleGeometry(.145,.38,4,8),armor);thigh.position.y=-.25;leg.add(thigh);
    const knee=new THREE.Mesh(new THREE.BoxGeometry(.24,.2,.2),metal);knee.position.set(0,-.48,.11);leg.add(knee);
    const shin=new THREE.Mesh(new THREE.CapsuleGeometry(.105,.37,4,8),dark);shin.position.set(0,-.69,-.015);leg.add(shin);
    const boot=new THREE.Mesh(new THREE.BoxGeometry(.27,.16,.43),dark);boot.position.set(0,-.91,.12);leg.add(boot);
    const sole=new THREE.Mesh(new THREE.BoxGeometry(.28,.045,.4),accentMat);sole.position.set(0,-.99,.13);leg.add(sole);
  }
  // A compact rifle gives the silhouette a readable combat pose.
  const rifle=new THREE.Group();rifle.position.set(.02,-.3,.24);rifle.rotation.x=-.08;torso.add(rifle);
  const receiver=new THREE.Mesh(new THREE.BoxGeometry(.14,.14,.62),dark);receiver.position.z=.08;rifle.add(receiver);
  const barrel=new THREE.Mesh(new THREE.CylinderGeometry(.028,.028,.55,8),metal);barrel.rotation.x=Math.PI/2;barrel.position.set(0,.015,.55);rifle.add(barrel);
  const stock=new THREE.Mesh(new THREE.BoxGeometry(.12,.13,.2),armor);stock.position.z=-.31;rifle.add(stock);
  const sight=new THREE.Mesh(new THREE.BoxGeometry(.07,.07,.14),accentMat);sight.position.set(0,.1,.08);rifle.add(sight);
  g.userData.rig={torso,headRig,leftArm,rightArm,leftLeg,rightLeg,rifle};
  g.traverse(o=>{if(o.isMesh)o.frustumCulled=true;});
  return g;
}
function animateActor(g,speed=0,time=0){
  const rig=g?.userData?.rig;if(!rig)return;
  const blend=clamp(speed/4.5,0,1),phase=time*(6+Math.min(speed,12)*.45),swing=Math.sin(phase)*.62*blend;
  rig.leftLeg.rotation.x=swing;rig.rightLeg.rotation.x=-swing;
  rig.leftArm.rotation.x=-swing*.72-.08;rig.rightArm.rotation.x=swing*.72-.18;
  rig.leftArm.rotation.z=-.04;rig.rightArm.rotation.z=.04;
  rig.torso.position.y=1.08+(blend?Math.abs(Math.sin(phase*2))*.035:0);
  rig.torso.rotation.x=blend?-.035*blend:0;
  rig.headRig.rotation.x=blend?Math.sin(phase*2)*.018:0;
  rig.rifle.rotation.x=-.08+Math.sin(phase*2)*.025*blend;
}
function spawnPoint(id){
  // Keep every slot away from the center pillars, cover blocks and jump-pad trigger areas.
  // The old p2/p3 slots were placed directly inside the x=±40 center pillars.
  const points=[
    {x:-10,z:-44,yaw:-2.92},
    {x:10,z:44,yaw:.22},
    {x:-42,z:14,yaw:-1.25},
    {x:42,z:-14,yaw:1.89},
    {x:-42,z:-42,yaw:-Math.PI*.75},
    {x:42,z:42,yaw:Math.PI*.25}
  ];
  const slot=id==='host'?0:clamp(Number(String(id).replace(/\D/g,''))||1,1,5);
  const scaled=point=>({...point,x:point.x*stageScale,z:point.z*stageScale});
  const safe=point=>{
    if(collides(point.x,point.z,.9,0,1.8))return false;
    return !jumpPads.some(pad=>{
      const dx=point.x-pad.x,dz=point.z-pad.z,c=Math.cos(pad.yaw),sn=Math.sin(pad.yaw);
      const localX=dx*c-dz*sn,localZ=dx*sn+dz*c;
      return Math.abs(localX)<3.1&&Math.abs(localZ)<3.9;
    });
  };
  for(let offset=0;offset<points.length;offset++){
    const candidate=scaled(points[(slot+offset)%points.length]);
    if(safe(candidate))return candidate;
  }
  return scaled(points[slot]);
}
function makePlayerRow(id){const sp=spawnPoint(id),n=id==='host'?0:Number(String(id).replace(/\D/g,''))||1,isLocal=id===myId||id==='host';const cls=isLocal?profile.character:'vanguard';const maxHp=CHARACTER_DEFS[cls]?.hp||100;return {id,name:isLocal?(profile.name||'OPERATOR'):(id==='host'?'HOST':'PLAYER '+n),color:isLocal?profile.color:'#'+playerPalette[n%playerPalette.length].toString(16).padStart(6,'0'),character:cls,bodySkin:isLocal?(profile.bodySkin||'standard'):'standard',x:sp.x,y:0,z:sp.z,yaw:sp.yaw,pitch:0,vx:0,vy:0,vz:0,hp:maxHp,maxHp,kills:0,score:0,streak:0,respawn:0,shield:0,overdrive:0,repairLock:0,shockCooldown:0,crouch:false,interact:false,q:0};}
function initPlayer(){const sp=spawnPoint(myId);player={pos:v3(sp.x,0,sp.z),vel:v3(),yaw:sp.yaw,pitch:0,hp:(CHARACTER_DEFS[profile.character]?.hp||100),grounded:true,score:0,respawn:0,invuln:0,fireSeq:0,padCooldown:0,knockbackTimer:0,crouch:false,eyeHeight:1.65};camera.position.set(sp.x,1.65,sp.z);camera.rotation.set(0,sp.yaw,0,'YXZ');}
function initBots(){bots=[];for(let i=0;i<6;i++){const a=i*Math.PI/3;const elite=i===5;const bot={id:nextBotId++,elite,pos:v3(Math.sin(a)*30*stageScale,0,Math.cos(a)*30*stageScale),vel:v3(),hp:elite?260:100,maxHp:elite?260:100,alive:true,fireAt:rand(.5,2),think:rand(0,1),strafe:i%2?1:-1,knockbackTime:0,group:makeActor(elite?0xff9a32:(i%2?0xff387f:0xa847ff),elite?0xffe36d:(i%2?0xffc35a:0x6dfff4)),respawn:0};if(elite)bot.group.scale.setScalar(1.28);bot.group.position.copy(bot.pos);scene.add(bot.group);bots.push(bot);}}
function disposeActor(root){if(!root)return;root.traverse(o=>{if(o.geometry)o.geometry.dispose();if(o.material){for(const m of Array.isArray(o.material)?o.material:[o.material])m?.dispose?.();}});}
function clearActors(){for(const b of bots){scene.remove(b.group);disposeActor(b.group);}bots=[];for(const rec of remotePlayers.values()){scene.remove(rec.avatar);disposeActor(rec.avatar);}remotePlayers.clear();}
function startGame(nextMode){
  mode=nextMode;activeGameType='ffa';activeMap=selectedMap;gameOver=false;running=true;keys={};mouseDown=false;matchTime=240;
  weaponIndex=0;semiFired=false;sniperAiming=false;weaponAmmo=WEAPONS.map(w=>w.mag);weaponReserve=WEAPONS.map(w=>w.reserve);ammo=weaponAmmo[0];reserve=weaponReserve[0];
  kills=0;streak=0;totalDamage=0;reloadTimer=0;fireTimer=0;reloadDuration=WEAPONS[0].reload;seq=0;shotSeq=0;netTimer=0;lastWorldSeq=0;lastSprint=false;pingSent=0;pingMs=0;
  lastSpaceTapAt=0;jetpackPending=false;jetpackBoostTimer=0;jetpackFxTimer=0;jetpackTrailTimer=0;jetpackCharges=2;jetpackCooldown=0;$('jetpackFlash').classList.remove('active');
  shieldCooldown=0;shockCooldown=0;airBrakeCooldown=0;airBrakeActive=false;airBrakeElapsed=0;airBrakeVelocity.set(0,0,0);airBrakePosition.set(0,0,0);overdriveTimer=0;shieldVisual=0;
  seenShots.clear();seenRemoteFx.clear();lastHudKills=0;worldSeq=0;remoteAudioClock.clear();
  for(const fx of remoteMuzzleFx){fx.life=0;fx.group.visible=false;}const localFx=camera?.userData?.localMuzzleFx;if(localFx){localFx.life=0;localFx.group.visible=false;}
  for(const shell of shellCasings){shell.life=0;shell.mesh.visible=false;}for(const r of impactRings){scene?.remove(r.mesh);r.mesh.geometry.dispose();r.mesh.material.dispose();}impactRings=[];recoil=0;weaponKick=0;
  for(const w of shockWaves){scene?.remove(w.mesh);w.mesh.geometry.dispose();w.mesh.material.dispose();}shockWaves=[];for(const p of pickups){p.active=true;p.group.visible=true;p.respawn=0;}
  if(!renderer){selectedMap=activeMap;initRenderer();}else if(activeMap!==builtMap){selectedMap=activeMap;rebuildCurrentMap();builtMap=activeMap;}
  camera.fov=84;camera.updateProjectionMatrix();clearActors();initPlayer();playerRoster=new Map();
  if(mode==='online'){
    if(isHost){playerRoster.set('host',makePlayerRow('host'));for(const entry of hostConnections.values())playerRoster.set(entry.id,makePlayerRow(entry.id));}
    else playerRoster.set(myId,makePlayerRow(myId));
    if(isHost)for(const row of playerRoster.values())if(row.id!=='host')ensureRemotePlayer(row.id,row);
  }else initBots();
  $('menu').style.display='none';$('hud').style.display='block';$('pause').style.display='none';$('touch').style.display=('ontouchstart'in window)?'block':'none';
  $('modeLabel').textContent='FREE FOR ALL // '+activeMap.toUpperCase();$('roomLabel').textContent=mode==='online'?(isHost?'ROOM '+roomCode:'ROOM CONNECTED'):'';
  $('feed').innerHTML='';$('mag').textContent=ammo;$('reserve').textContent=reserve;$('kills').textContent='00';$('hp').textContent=String(player.hp);$('hp').nextElementSibling.textContent=' / '+(CHARACTER_DEFS[profile.character]?.hp||100);$('hpbar').style.width=(player.hp/(CHARACTER_DEFS[profile.character]?.hp||100)*100)+'%';
  $('streak').textContent='0';$('damageStat').textContent='0';$('crouchState').textContent='OFF';$('crouchBtn').classList.remove('active');$('crouchBtn').textContent='CROUCH';$('sniperBtn').classList.remove('active');$('sniperBtn').textContent='SNIPE';$('sniperScope').style.display='none';$('matchEndOverlay').style.display='none';
  const weaponParts=camera.userData.weaponParts;if(weaponParts){weaponParts.sniperKit.visible=false;weaponParts.side.material.color.setHex(0x59f5ff);weaponParts.stripe.material.color.setHex(0xff398e);}camera.userData.weapon.scale.set(1,1,1);
  $('ping').textContent=mode==='solo'?'LOCAL':isHost?'HOST':'--';$('deathOverlay').style.display='none';$('lowHealth').classList.remove('active');updateWeaponHud();renderScoreboard();applyGraphicsSettings();
  $('abilityHud').style.display='flex';$('ammo').style.display='block';document.querySelector('.crosshair').style.display='block';
  audio();clock.start();lastFrame=clockNow();lastRenderAt=0;accumulator=0;if(!loopActive){loopActive=true;requestAnimationFrame(loop);}canvas.requestPointerLock?.();
  showToast(mode==='solo'?'ELIMINATE ALL HOSTILES':'FREE FOR ALL // '+PLAYER_LIMIT+' OPERATORS');setTimeout(()=>{if(running&&!pointerLocked)showToast('CLICK THE ARENA TO LOCK AIM');},650);
}
function startNextRound(){
  if(!gameOver)return;
  if(mode==='online'){
    if(!isHost)return;
    const map=activeMap;
    for(const entry of hostConnections.values()){entry.stateSeq=-1;entry.lastShotAt=0;entry.lastStateAt=0;}
    hostBroadcast({t:'matchRestart',map});
    selectedMap=map;startGame('online');
    setNetStatus('ROOM '+roomCode+' // '+(hostConnections.size+1)+'/6 OPERATORS');
    return;
  }
  startGame('solo');
}
function exitToMenu(){running=false;document.exitPointerLock?.();$('hud').style.display='none';$('pause').style.display='none';$('hub').style.display='none';$('abilityHud').style.display='flex';$('ammo').style.display='block';$('menu').style.display='grid';$('touch').style.display='none';document.querySelector('.crosshair').style.display='block';keys={};mouseDown=false;padFire=false;closePeer();}

function getForward(yaw){return v3(-Math.sin(yaw),0,-Math.cos(yaw));}
function getRight(yaw){return v3(Math.cos(yaw),0,-Math.sin(yaw));}
function collides(x,z,r=.48,y=0,height=1.7){
  const boundary=49*stageScale;
  if(Math.abs(x)>boundary-r||Math.abs(z)>boundary-r)return true;
  for(const o of obstacles){
    if(x+r<=o.minX||x-r>=o.maxX||z+r<=o.minZ||z-r>=o.maxZ)continue;
    const top=Number.isFinite(o.maxY)?o.maxY:3.3;
    const bottom=Number.isFinite(o.minY)?o.minY:0;
    // Standing on a roof is not a side collision. The player can walk off its edge.
    if(y>=top-.08)continue;
    if(y+height>bottom+.04&&y<top-.04)return true;
  }
  return false;
}
function moveActor(pos,vel,dt,r=.48,height=1.7){
  const nx=pos.x+vel.x*dt,nz=pos.z+vel.z*dt;
  if(!collides(nx,pos.z,r,pos.y,height))pos.x=nx;else vel.x*= -.15;
  if(!collides(pos.x,nz,r,pos.y,height))pos.z=nz;else vel.z*= -.15;
}
function landingHeight(x,z,previousY,nextY,r=.48){
  let floor=0;
  for(const surface of platforms){
    if(x+r<=surface.minX||x-r>=surface.maxX||z+r<=surface.minZ||z-r>=surface.maxZ)continue;
    if(previousY>=surface.top-.08&&nextY<=surface.top+.02)floor=Math.max(floor,surface.top);
  }
  return floor;
}
function respawnLocal(){const sp=spawnPoint('host');$('lowHealth').classList.remove('active');player.pos.set(sp.x,0,sp.z);player.yaw=sp.yaw;player.vel.set(0,0,0);player.knockbackTimer=0;player.hp=CHARACTER_DEFS[profile.character]?.hp||100;player.invuln=2;player.crouch=false;player.eyeHeight=1.65;updateCrouchHud();showToast('REDEPLOYED');}
function updateCrouchHud(){const active=!!player?.crouch;$('crouchState').textContent=active?'ON':'OFF';$('crouchBtn').classList.toggle('active',active);$('crouchBtn').textContent=active?'CROUCHED':'CROUCH';}
function toggleCrouch(){if(!running||!player||player.hp<=0)return;player.crouch=!player.crouch;updateCrouchHud();showToast(player.crouch?'CROUCH // ACTIVE':'STANDING');}
function setSniperAiming(active){const next=!!active&&weaponIndex===3;if(sniperAiming===next)return;sniperAiming=next;if(camera){camera.fov=sniperAiming?24:84;camera.updateProjectionMatrix();}$('sniperScope').style.display=sniperAiming?'block':'none';document.querySelector('.crosshair').style.display=sniperAiming?'none':'block';$('sniperBtn').classList.toggle('active',sniperAiming);$('sniperBtn').textContent=sniperAiming?'4X AIM':'SNIPE';if(sniperAiming)showToast('LYNX // 4X OPTIC');}
function toggleTouchSniper(){if(weaponIndex!==3){switchWeapon(3);return;}setSniperAiming(!sniperAiming);}
function pollGamepad(dt){
  if(!navigator.getGamepads){padMove={x:0,y:0};padLook={x:0,y:0};padFire=false;return;}
  const pads=navigator.getGamepads();let pad=gamepadIndex>=0?pads[gamepadIndex]:null;if(!pad){pad=Array.from(pads).find(Boolean)||null;gamepadIndex=pad?pad.index:-1;}
  if(!pad){padMove={x:0,y:0};padLook={x:0,y:0};padFire=false;return;}
  const dead=v=>Math.abs(v)<.14?0:Math.sign(v)*((Math.abs(v)-.14)/.86);
  padMove={x:dead(pad.axes[0]||0),y:-dead(pad.axes[1]||0)};padLook={x:dead(pad.axes[2]||0),y:dead(pad.axes[3]||0)};
  if(running&&player){const sens=sniperAiming?profile.sniperSensitivity:profile.sensitivity;player.yaw-=padLook.x*2.35*dt*(sens/.00225);player.pitch=clamp(player.pitch+padLook.y*1.75*dt*(sens/.00225),-1.42,1.42);camera.rotation.set(player.pitch,player.yaw,0,'YXZ');}
  const buttons=pad.buttons||[],pressed=i=>!!buttons[i]?.pressed,edge=i=>pressed(i)&&!gamepadPrev[i];
  padFire=pressed(7)||((buttons[7]?.value||0)>.22);padAim=pressed(6);
  if(running){if(edge(0))touchJump=true;if(edge(1))toggleCrouch();if(edge(2))startReload();if(edge(3))switchWeapon((weaponIndex+1)%WEAPONS.length);if(edge(4))activateShield();if(edge(5))activateShockwave();if(edge(6)&&weaponIndex===3)setSniperAiming(true);if(!pressed(6)&&sniperAiming)setSniperAiming(false);keys.ShiftLeft=pressed(10);}
  gamepadPrev=buttons.map(b=>!!b.pressed);if($('gamepadStatus'))$('gamepadStatus').textContent='接続: '+pad.id.slice(0,32);
}
window.addEventListener('gamepadconnected',e=>{gamepadIndex=e.gamepad.index;showToast('GAMEPAD CONNECTED');if($('gamepadStatus'))$('gamepadStatus').textContent='接続: '+e.gamepad.id.slice(0,32);});
window.addEventListener('gamepaddisconnected',e=>{if(e.gamepad.index===gamepadIndex){gamepadIndex=-1;padFire=false;padMove={x:0,y:0};if($('gamepadStatus'))$('gamepadStatus').textContent='未接続';}});
function startAirBrake(){
  if(!running||gameOver||!player||player.hp<=0||player.grounded||player.pos.y<=.15||airBrakeActive||airBrakeCooldown>0||$('pause').style.display==='grid')return;
  airBrakeActive=true;airBrakeElapsed=0;airBrakeCooldown=2;
  airBrakePosition.copy(player.pos);
  airBrakeVelocity.copy(player.vel);
  player.vel.set(0,0,0);
  updateAbilityHud();showToast('AIR BRAKE // HOLD');
}
function stopAirBrake(restoreVelocity=true){
  if(!airBrakeActive)return;
  airBrakeActive=false;
  if(player&&restoreVelocity){player.pos.copy(airBrakePosition);player.vel.copy(airBrakeVelocity);}
  keys.KeyE=false;
  updateAbilityHud();
}
function activateJetpack(){
  if(!running||gameOver||!player||player.hp<=0||player.grounded||jetpackCharges<=0)return;
  jetpackCharges--;if(jetpackCharges===0)jetpackCooldown=3;
  const forward=getForward(player.yaw);
  player.vel.x+=forward.x*46;
  player.vel.z+=forward.z*46;
  player.vel.y=Math.max(player.vel.y+7,16);
  player.grounded=false;
  jetpackBoostTimer=1.45;jetpackFxTimer=.72;jetpackTrailTimer=0;
  const flash=$('jetpackFlash');flash.classList.remove('active');void flash.offsetWidth;flash.classList.add('active');
  soundJetpack();
  const exhaust=v3(player.pos.x-forward.x*.65,player.pos.y+.25,player.pos.z-forward.z*.65);
  spawnBurst(exhaust,0x67efff,38,12);spawnBurst(exhaust,0xffd68a,14,7);
  updateAbilityHud();showToast('JETPACK // BOOST '+(2-jetpackCharges)+'/2');
}
function updatePlayer(dt){
  if(airBrakeCooldown>0)airBrakeCooldown=Math.max(0,airBrakeCooldown-dt);
  if(player.hp<=0){stopAirBrake(false);camera.position.set(player.pos.x,player.pos.y+(player.crouch?1.04:1.65),player.pos.z);return;}
  if(airBrakeActive){
    airBrakeElapsed+=dt;
    if(!keys.KeyE||airBrakeElapsed>=2)stopAirBrake(true);
    else{
      // Freeze position and gravity, but retain the pre-brake velocity for release.
      player.pos.copy(airBrakePosition);player.vel.set(0,0,0);
      if(player.invuln>0)player.invuln-=dt;if(shieldVisual>0)shieldVisual=Math.max(0,shieldVisual-dt);
      recoil*=Math.exp(-dt*9.5);weaponKick*=Math.exp(-dt*22);
      player.eyeHeight+=((player.crouch?1.04:1.65)-player.eyeHeight)*(1-Math.exp(-18*dt));
      camera.position.set(player.pos.x,player.pos.y+player.eyeHeight,player.pos.z);
      camera.rotation.set(player.pitch-recoil,player.yaw,0,'YXZ');
      const w=camera.userData.weapon;if(w){w.position.y=-.31-(player.crouch?.075:0)-weaponKick*.14;w.position.z=-.66+weaponKick;w.rotation.x=-.04+weaponKick*.45;}
      return;
    }
  }
  const forward=getForward(player.yaw),right=getRight(player.yaw);let ix=0,iz=0;
  if(keys.KeyW||keys.ArrowUp)iz+=1;if(keys.KeyS||keys.ArrowDown)iz-=1;if(keys.KeyD||keys.ArrowRight)ix+=1;if(keys.KeyA||keys.ArrowLeft)ix-=1;
  if(touchMove.x||touchMove.y){ix+=touchMove.x;iz+=touchMove.y;}if(padMove.x||padMove.y){ix+=padMove.x;iz+=padMove.y;}
  const inputLen=Math.hypot(ix,iz);if(inputLen>1){ix/=inputLen;iz/=inputLen;}
  const knocked=player.knockbackTimer>0,launched=Math.max(0,player.knockbackTimer-dt)>0;
  const crouch=!!player.crouch,wish=right.multiplyScalar(ix).add(forward.multiplyScalar(iz));
  const sprint=!crouch&&(keys.ShiftLeft||keys.ShiftRight),classDef=CHARACTER_DEFS[profile.character]||CHARACTER_DEFS.vanguard;
  const max=(crouch?7.2:sprint?19:13.5)*classDef.speed;
  const accel=wish.lengthSq()?(launched?1.15:crouch?7:9):0;
  if(sprint&&!lastSprint&&Math.hypot(player.vel.x,player.vel.z)>2)soundDash();lastSprint=sprint;

  // Launch pads and the regular jump are input events; their resulting velocity is
  // passed into the Rust simulation for gravity, movement and collision resolution.
  if(player.padCooldown>0)player.padCooldown=Math.max(0,player.padCooldown-dt);
  if(player.grounded&&player.padCooldown<=0){
    for(const pad of jumpPads){
      const dx=player.pos.x-pad.x,dz=player.pos.z-pad.z,c=Math.cos(pad.yaw),sn=Math.sin(pad.yaw);
      const localX=dx*c-dz*sn,localZ=dx*sn+dz*c;
      if(Math.abs(localX)<2.75&&Math.abs(localZ)<3.55){
        player.vel.y=15.2;player.vel.x+=-Math.sin(pad.yaw)*6.5;player.vel.z+=-Math.cos(pad.yaw)*6.5;
        player.grounded=false;player.padCooldown=1.1;soundLaunch();spawnBurst(v3(pad.x,.9,pad.z),pad.color,32,9);showToast('JUMP PAD // LAUNCH');break;
      }
    }
  }
  if((keys.Space||touchJump)&&player.grounded){player.vel.y=8.2;player.grounded=false;touchJump=false;}
  if(jetpackPending){jetpackPending=false;if(!player.grounded)activateJetpack();}

  let speed=0;
  if(physicsWorld){
    const result=physicsWorld.step_player(
      player.pos.x,player.pos.y,player.pos.z,player.vel.x,player.vel.y,player.vel.z,
      dt,wish.x,wish.z,max,accel,crouch,player.grounded,jetpackBoostTimer,
      player.knockbackTimer,.48,1.7,22,
    );
    player.pos.set(result.x,result.y,result.z);player.vel.set(result.vx,result.vy,result.vz);
    player.grounded=result.grounded;player.knockbackTimer=result.knockback_timer;speed=result.speed;
    if(result.landed&&result.fall_speed<-5)soundLand(clamp(-result.fall_speed/15,.35,1.6));
  }else{
    if(knocked)player.knockbackTimer=Math.max(0,player.knockbackTimer-dt);
    if(wish.lengthSq()){
      wish.normalize().multiplyScalar(launched?max*.28:max);
      const response=1-Math.exp(-accel*dt);player.vel.x+=(wish.x-player.vel.x)*response;player.vel.z+=(wish.z-player.vel.z)*response;
    }else{
      const fr=Math.exp(-(launched?.72:!player.grounded?(jetpackBoostTimer>0?.22:1.65):5.8)*dt);
      player.vel.x*=fr;player.vel.z*=fr;
    }
    speed=Math.hypot(player.vel.x,player.vel.z);const speedLimit=max+(jetpackBoostTimer>0?44*clamp(jetpackBoostTimer/1.45,0,1):0);
    if(speed>speedLimit){player.vel.x*=speedLimit/speed;player.vel.z*=speedLimit/speed;}
    const wasAirborne=!player.grounded,fallSpeed=player.vel.y,previousY=player.pos.y;
    player.vel.y-=22*dt;player.pos.y+=player.vel.y*dt;moveActor(player.pos,player.vel,dt,.48,1.7);
    const floorY=landingHeight(player.pos.x,player.pos.z,previousY,player.pos.y,.48);
    if(player.vel.y<=0&&player.pos.y<=floorY&&previousY>=floorY-.08){player.pos.y=floorY;player.vel.y=0;player.grounded=true;if(wasAirborne&&fallSpeed<-5)soundLand(clamp(-fallSpeed/15,.35,1.6));}
    else player.grounded=false;
  }
  if(player.invuln>0)player.invuln-=dt;if(shieldVisual>0)shieldVisual=Math.max(0,shieldVisual-dt);
  recoil*=Math.exp(-dt*9.5);weaponKick*=Math.exp(-dt*22);
  const bob=speed>.6&&player.grounded?Math.sin(clock.elapsedTime*13)*Math.min(crouch?.014:.035,speed*.002):0;
  player.eyeHeight+=((crouch?1.04:1.65)-player.eyeHeight)*(1-Math.exp(-18*dt));
  camera.position.set(player.pos.x,player.pos.y+player.eyeHeight+bob,player.pos.z);
  const targetFov=sniperAiming?24:84+(jetpackFxTimer>0?10*(jetpackFxTimer/.68):0);
  if(Math.abs(camera.fov-targetFov)>.15){camera.fov=targetFov;camera.updateProjectionMatrix();}
  camera.rotation.set(player.pitch-recoil,player.yaw,0,'YXZ');
  const w=camera.userData.weapon;if(w){w.position.y=-.31-(crouch?.075:0)+bob*.35-weaponKick*.14;w.position.z=-.66+(speed>.6?Math.sin(clock.elapsedTime*13)*.018:0)+weaponKick;w.rotation.x=-.04+(speed>.6?Math.sin(clock.elapsedTime*13)*.015:0)+weaponKick*.45;}
}
function actorHit(origin,dir,actorPos,maxRange=75,crouched=false){
  if(physicsWorld){const hit=physicsWorld.actor_hit(origin.x,origin.y,origin.z,dir.x,dir.y,dir.z,actorPos.x,actorPos.y,actorPos.z,maxRange,crouched);return hit.hit?{dist:hit.distance,damage:hit.damage,head:hit.head}:null;}
  const head=v3(actorPos.x,actorPos.y+(crouched?1.2:1.78),actorPos.z),ht=head.clone().sub(origin),ha=ht.dot(dir);
  if(ha>=0&&ha<maxRange&&origin.clone().addScaledVector(dir,ha).distanceTo(head)<(crouched?.235:.29))return {dist:ha,damage:68,head:true};
  const center=v3(actorPos.x,actorPos.y+(crouched?.69:1.02),actorPos.z),to=center.clone().sub(origin),along=to.dot(dir);if(along<0||along>maxRange)return null;const closest=origin.clone().addScaledVector(dir,along);const d=closest.distanceTo(center);if(d<(crouched?.54:.66))return {dist:along,damage:34,head:false};return null;
}
function lineBlocked(origin,dir,dist){const ray=new THREE.Raycaster(origin,dir,0,dist);const hits=ray.intersectObjects(coverMeshes,false);return hits.length>0&&hits[0].distance<dist;}
function triggerWeaponMuzzle(w){
  const fx=camera?.userData?.localMuzzleFx;if(!fx)return;const colors=[0x64efff,0xffa047,0x9c9bff,0xffd777],c=colors[w]||colors[0];fx.max=w===3?.17:.082;fx.life=fx.max;fx.group.visible=true;const scale=w===1?1.5:w===2?1.12:w===3?1.3:1.0;fx.group.scale.set(scale,w===1?1.38:w===3?1.18:1,w===1?1.18:w===3?1.3:1);fx.parts.forEach((part,i)=>{part.material.color.setHex(i===1?0xfff4cf:c);part.material.opacity=i===0?.98:i===1?.93:.84;});fx.light.color.setHex(c);fx.light.intensity=w===1?2.2:w===2?1.55:w===3?2.5:1.25;
}
function fire(){
  if(!running||player.hp<=0||reloadTimer>0||ammo<=0||fireTimer>0)return;
  const w=WEAPONS[weaponIndex];if(!w.auto&&semiFired)return;if(!w.auto)semiFired=true;ammo--;weaponAmmo[weaponIndex]=ammo;fireTimer=60/(w.rpm*(overdriveTimer>0?1.42:1));
  const speed=Math.hypot(player.vel.x,player.vel.z),spread=w.spread+Math.min(.022,speed*.0009),base=camera.getWorldDirection(v3()),dirs=[];
  for(let i=0;i<w.pellets;i++){const d=base.clone();d.x+=rand(-spread,spread);d.y+=rand(-spread*(w.pellets>1?.72:1),spread*(w.pellets>1?.72:1));d.z+=rand(-spread,spread);dirs.push(d.normalize());}
  const origin=camera.position.clone(),color=w.id==='nova'?0xffbd62:w.id==='pulse'?0x91a8ff:w.id==='lynx'?0xffd777:0x6af7ff;
  // Sniper traces are longer and thinner; automatic weapons keep short traces to protect visibility.
  const muzzleOrigin=camera.localToWorld(v3(.34,-.305,weaponIndex===3?-2.02:-1.67));
  for(const d of dirs)tracer(muzzleOrigin,muzzleOrigin.clone().addScaledVector(d,w.id==='lynx'?34:w.id==='nova'?8:13),color,w.id==='lynx'?.11:.045,w.id==='lynx'?.9:.72);
  soundShot(weaponIndex);triggerWeaponMuzzle(weaponIndex);if(weaponIndex!==2)spawnShellCasing(weaponIndex);
  spawnBurst(muzzleOrigin.clone().addScaledVector(base,.22),color,w.id==='nova'?13:w.id==='pulse'?9:w.id==='lynx'?18:7,w.id==='nova'?4.6:w.id==='lynx'?7.5:3.1);
  recoil=clamp(recoil+(w.id==='nova'?.02:w.id==='pulse'?.011:w.id==='lynx'?.034:.007),0,.14);weaponKick=Math.min(.19,weaponKick+(w.id==='nova'?.06:w.id==='pulse'?.038:w.id==='lynx'?.105:.03));
  if(mode==='solo'){
    let total=0;for(const d of dirs){let target=null,best=1e9,hit=null;for(const b of bots){if(!b.alive)continue;const h=actorHit(origin,d,b.pos,w.range);if(h&&h.dist<best&&!lineBlocked(origin,d,h.dist)){best=h.dist;target=b;hit=h;}}if(target&&hit){const dmg=weaponIndex===3?target.hp:(hit.head?w.head:w.damage);damageBot(target,dmg,weaponIndex);weaponImpactFx(v3(target.pos.x,target.pos.y+(hit.head?1.78:1.05),target.pos.z),weaponIndex,hit.head);total+=dmg;if(hit.head)headshotFx();}}if(total>0)hitFx();
  }else if(isHost){
    syncHostLocalRow();const packet={s:++shotSeq,w:weaponIndex,d:dirs.map(v=>[v.x,v.y,v.z])};hostProcessShot('host',packet);broadcastShotFx('host',packet);
  }else{
    sendShot(dirs,weaponIndex);
  }
  if(ammo===0)startReload();updateWeaponHud();
}
function killCelebration(count=1){
  const title=count>=5?'RAMPAGE':count===4?'QUAD ELIM':count===3?'TRIPLE ELIM':count===2?'DOUBLE ELIM':'ELIMINATION';
  $('killTitle').textContent=title;$('killSub').textContent=count>=3?'OVERDRIVE CHAIN // '+count+'X':'TARGET CONFIRMED';
  const banner=$('killBanner'),flash=$('killFlash');banner.classList.remove('show');flash.classList.remove('pop');void banner.offsetWidth;void flash.offsetWidth;banner.classList.add('show');flash.classList.add('pop');soundKill();
}
function showKillStreakAnnouncement(name,count){const tier=count>=20?'UNSTOPPABLE':count>=15?'DOMINATING':count>=10?'RAMPAGE':'KILLING SPREE';$('killTitle').textContent=tier;$('killSub').textContent=String(name||'OPERATOR').toUpperCase()+' // '+count+' KILL STREAK';const banner=$('killBanner'),flash=$('killFlash');banner.classList.remove('show');flash.classList.remove('pop');void banner.offsetWidth;void flash.offsetWidth;banner.classList.add('show');flash.classList.add('pop');soundKill();showToast((name||'OPERATOR')+' // '+count+' KILL STREAK');}
function damageBot(bot,dmg,w=weaponIndex){if(!bot.alive)return;const applied=w===3?bot.hp:dmg;bot.hp-=applied;totalDamage+=applied;$('damageStat').textContent=totalDamage;$('hitmarker').classList.remove('show');void $('hitmarker').offsetWidth;$('hitmarker').classList.add('show');if(bot.hp<=0){bot.alive=false;bot.group.visible=false;bot.respawn=bot.elite?7.5:4.2;spawnBurst(v3(bot.pos.x,1,bot.pos.z),bot.elite?0xffb64d:0xff4c9a,48,13);soundExplosion(1.15);kills++;streak++;$('kills').textContent=String(kills).padStart(2,'0');$('streak').textContent=streak;killCelebration(streak);feed('YOU  ›  '+(bot.elite?'ELITE TITAN':'HOSTILE-'+bot.id));if(streak%3===0){overdriveTimer=6;showToast('KILL STREAK // OVERDRIVE');}else showToast(bot.elite?'ELITE ELIMINATED':'TARGET ELIMINATED');}}
function headshotFx(){$('killSub').textContent='HEADSHOT // CRITICAL HIT';soundHeadshot();spawnBurst(camera.position.clone().add(camera.getWorldDirection(v3()).multiplyScalar(8)),0xfff078,16,5);}
function hitFx(){soundHit(false,true);$('hitmarker').classList.remove('show');void $('hitmarker').offsetWidth;$('hitmarker').classList.add('show');}
function startReload(){const w=WEAPONS[weaponIndex];if(reloadTimer>0||ammo===w.mag||reserve<=0||player.hp<=0)return;soundReload();reloadDuration=w.reload;reloadTimer=reloadDuration;$('reloadbar').style.opacity=1;$('reloadfill').style.width='0%';showToast('RELOADING');}
function updateReload(dt){if(reloadTimer>0){reloadTimer-=dt;$('reloadfill').style.width=`${(1-reloadTimer/reloadDuration)*100}%`;if(reloadTimer<=0){const n=Math.min(WEAPONS[weaponIndex].mag-ammo,reserve);ammo+=n;reserve-=n;weaponAmmo[weaponIndex]=ammo;weaponReserve[weaponIndex]=reserve;$('mag').textContent=ammo;$('reserve').textContent=reserve;$('reloadbar').style.opacity=0;updateWeaponHud();}}}
function botDamage(dmg){if(player.invuln>0||player.hp<=0)return;const reduced=shieldVisual>0?dmg*.42:dmg;player.hp=Math.max(0,player.hp-reduced);if(shieldVisual>0)soundShieldImpact();else soundDamage();$('lowHealth').classList.toggle('active',player.hp>0&&player.hp<28);$('damage').style.opacity='.68';setTimeout(()=>$('damage').style.opacity='0',110);if(player.hp<=0){streak=0;$('streak').textContent='0';showToast('ELIMINATED');$('deathOverlay').style.display='grid';setTimeout(()=>{if(running&&mode==='solo'){respawnLocal();$('deathOverlay').style.display='none';}},1800);}}
function updateBots(dt){
  for(const b of bots){if(!b.alive){b.respawn-=dt;if(b.respawn<=0){const a=rand(0,Math.PI*2);b.pos.set(Math.cos(a)*rand(25,38)*stageScale,0,Math.sin(a)*rand(25,38)*stageScale);b.vel.set(0,0,0);b.knockbackTime=0;b.hp=b.maxHp;b.alive=true;b.group.visible=true;}continue;}
    b.think-=dt;if(b.think<=0){b.think=rand(.45,.9);b.strafe=Math.random()<.5?-1:1;}
    const knocked=b.knockbackTime>0;if(knocked)b.knockbackTime=Math.max(0,b.knockbackTime-dt);
    let dist;
    if(physicsWorld){const steer=physicsWorld.steer_bot(b.pos.x,b.pos.z,player.pos.x,player.pos.z,b.strafe,b.vel.x,b.vel.z,dt,knocked);b.vel.x=steer.vx;b.vel.z=steer.vz;dist=steer.distance;}
    else{const to=v3(player.pos.x-b.pos.x,0,player.pos.z-b.pos.z);dist=to.length();if(dist>0.001)to.normalize();if(knocked){b.vel.x*=Math.exp(-.42*dt);b.vel.z*=Math.exp(-.42*dt);}else{const side=v3(-to.z,0,to.x).multiplyScalar(b.strafe);let wish=v3();if(dist>13)wish.add(to);else if(dist<7)wish.addScaledVector(to,-.65);wish.addScaledVector(side,.55);if(wish.lengthSq())wish.normalize().multiplyScalar(4.0);b.vel.x+=(wish.x-b.vel.x)*Math.min(1,2.8*dt);b.vel.z+=(wish.z-b.vel.z)*Math.min(1,2.8*dt);}}
    const previousY=b.pos.y;b.vel.y-=22*dt;b.pos.y+=b.vel.y*dt;moveActorWithPhysics(b.pos,b.vel,dt,.48,1.7);const floorY=landingHeightWithPhysics(b.pos.x,b.pos.z,previousY,b.pos.y,.48);if(b.vel.y<=0&&b.pos.y<=floorY&&previousY>=floorY-.08){b.pos.y=floorY;b.vel.y=0;}
    b.group.position.copy(b.pos);const yaw=Math.atan2(player.pos.x-b.pos.x,player.pos.z-b.pos.z);b.group.rotation.y=yaw;animateActor(b.group,Math.hypot(b.vel.x,b.vel.z),clock.elapsedTime);
    b.fireAt-=dt;if(dist<33&&b.fireAt<=0){b.fireAt=rand(.8,1.5);if(Math.random()<clamp(.65-dist*.012,.25,.58)){botDamage(rand(5,9));const a=v3(b.pos.x,1.4+b.pos.y,b.pos.z),z=v3(player.pos.x,1.2+player.pos.y,player.pos.z);tracer(a,z,0xff5aab);}}
  }
}

function localRosterRow(){return playerRoster.get(myId);}
function syncHostLocalRow(){const row=playerRoster.get('host');if(!row||!player)return;row.x=player.pos.x;row.y=player.pos.y;row.z=player.pos.z;row.yaw=player.yaw;row.pitch=player.pitch;row.crouch=!!player.crouch;row.vx=player.vel.x;row.vy=player.vel.y;row.vz=player.vel.z;row.airBrake=airBrakeActive;row.hp=player.hp;row.shield=Math.max(row.shield||0,shieldVisual>0?shieldVisual:0);row.overdrive=overdriveTimer;}
function ensureRemotePlayer(id,row=null){
  if(id===myId)return null;let rec=remotePlayers.get(id);if(rec&&row){const c=row.color||'',ch=row.character||'vanguard',sk=row.bodySkin||'standard';if(rec.cosmeticKey!==c+'|'+ch+'|'+sk){scene.remove(rec.avatar);disposeActor(rec.avatar);remotePlayers.delete(id);rec=null;}}if(rec)return rec;
  const idx=id==='host'?0:Math.min(5,Number(String(id).replace(/\D/g,''))||1),fallback=playerPalette[idx%playerPalette.length],color=row?.color?parseInt(String(row.color).replace('#',''),16):fallback,character=row?.character||'vanguard';
  const avatar=makeActor(color,0xe8fdff,character,row?.bodySkin||'standard');scene.add(avatar);rec={id,avatar,samples:[],state:row||makePlayerRow(id),cosmeticKey:(row?.color||'')+'|'+(row?.character||'vanguard')+'|'+(row?.bodySkin||'standard')};remotePlayers.set(id,rec);return rec;
}
function pushRemoteState(row){if(!row||row.id===myId)return;const rec=ensureRemotePlayer(row.id,row);if(!rec)return;rec.state={...row};rec.samples.push({...row,at:clockNow()});if(rec.samples.length>8)rec.samples.shift();}
function playerName(id){return id==='host'?'HOST':'PLAYER '+(Number(String(id).replace(/\D/g,''))||'?');}
function renderScoreboard(){
  const rows=Array.from(playerRoster.values()).sort((a,b)=>(b.kills||0)-(a.kills||0));$('playerCount').textContent=Math.max(1,rows.length)+'/6';
  const root=$('playerRows');root.innerHTML='';for(const row of rows){const el=document.createElement('div');el.className='score-row'+(row.hp<=0?' dead':'');const dot=document.createElement('i');dot.className='score-dot';const n=row.id==='host'?0:Math.min(5,Number(String(row.id).replace(/\D/g,''))||1);dot.style.color=row.color||('#'+playerPalette[n%playerPalette.length].toString(16).padStart(6,'0'));dot.style.background=dot.style.color;const name=document.createElement('span');name.textContent=row.id===myId?'YOU':row.name||playerName(row.id);const score=document.createElement('strong');score.textContent=String(row.kills||0).padStart(2,'0');el.append(dot,name,score);root.append(el);}
}
function updateLocalAuthoritative(row){if(!row||!player)return;const old=player.hp;player.hp=row.hp;if(Number.isFinite(row.shockCooldown)&&mode==='online')shockCooldown=Math.max(0,Number(row.shockCooldown));if(player.crouch!==!!row.crouch){player.crouch=!!row.crouch;updateCrouchHud();}kills=row.kills||0;streak=row.streak||0;overdriveTimer=Number(row.overdrive)||0;$('streak').textContent=String(streak);if(old>0&&row.hp<=0){$('lowHealth').classList.remove('active');player.vel.set(0,0,0);player.knockbackTimer=0;$('deathOverlay').style.display='grid';$('damage').style.opacity='.9';setTimeout(()=>$('damage').style.opacity='0',180);soundExplosion(.75);showToast('ELIMINATED');}if(old<=0&&row.hp>0){$('lowHealth').classList.remove('active');player.pos.set(row.x,row.y,row.z);player.vel.set(0,0,0);player.knockbackTimer=0;player.yaw=row.yaw;player.pitch=0;$('deathOverlay').style.display='none';showToast('REDEPLOYED');spawnBurst(player.pos.clone().add(v3(0,1,0)),0x70f5ff,30,8);soundShield();}kills=row.kills||0;$('hp').textContent=Math.ceil(player.hp);$('hpbar').style.width=(player.hp/(CHARACTER_DEFS[profile.character]?.hp||100)*100)+'%';$('lowHealth').classList.toggle('active',player.hp>0&&player.hp<28);$('kills').textContent=String(kills).padStart(2,'0');$('deathOverlay').style.display=player.hp<=0?'grid':'none';}
function updateOnlineHud(){const row=playerRoster.get(myId);if(row){updateLocalAuthoritative(row);if((row.kills||0)>lastHudKills){killCelebration(row.streak||((row.kills||0)-lastHudKills));if(row.overdrive>0){overdriveTimer=row.overdrive;showToast('KILL STREAK // OVERDRIVE');}lastHudKills=row.kills||0;}}renderScoreboard();for(const [id,rec] of remotePlayers){const r=playerRoster.get(id)||rec.state;rec.avatar.visible=!!r&&r.hp>0;}}
function hostBroadcast(packet,exceptId=null){for(const entry of hostConnections.values()){if(entry.id===exceptId||!entry.conn?.open)continue;try{entry.conn.send(packet);}catch(e){}}}
function serializeWorld(){return Array.from(playerRoster.values()).map(r=>({...r}));}
function broadcastWorld(){if(!isHost)return;syncHostLocalRow();const all=serializeWorld();for(const entry of hostConnections.values()){if(!entry.conn?.open)continue;const self=all.find(r=>r.id===entry.id);try{entry.conn.send({t:'world',q:++worldSeq,time:matchTime,players:all.filter(r=>r.id!==entry.id),self,ts:Date.now()});}catch(e){}}updateOnlineHud();}
function damageOnlinePlayer(targetId,damage,attackerId,isHeadshot=false,weaponId=0){
  if(!isHost||damage<=0)return;const target=playerRoster.get(targetId),attacker=playerRoster.get(attackerId);if(!target||target.hp<=0)return;
  const shielded=target.shield>0,finalDamage=weaponId===3?target.hp:(shielded?damage*.38:damage);target.hp=Math.max(0,target.hp-finalDamage);if(shielded)soundShieldImpact();if(attackerId===myId){totalDamage+=finalDamage;$('damageStat').textContent=Math.round(totalDamage);}
  const impact=v3(target.x,target.y+(isHeadshot?(target.crouch?1.2:1.78):(target.crouch?.69:1.05)),target.z);weaponImpactFx(impact,weaponId,isHeadshot);if(shielded)spawnBurst(impact,0x55eaff,10,4.2);if(attackerId!==myId){soundHit(!!isHeadshot,false);}if(target.hp<=0){target.respawn=2.6;target.streak=0;if(attacker){attacker.kills=(attacker.kills||0)+1;attacker.score=(attacker.score||0)+1;attacker.streak=(attacker.streak||0)+1;if(attacker.streak%3===0)attacker.overdrive=6;if(attacker.streak>=5&&attacker.streak%5===0){const announcement={t:'killStreak',name:attacker.name||playerName(attackerId),streak:attacker.streak};showKillStreakAnnouncement(announcement.name,announcement.streak);hostBroadcast(announcement);}if(attackerId===myId){}}
    spawnBurst(v3(target.x,target.y+1.1,target.z),0xff4c9a,52,15);soundExplosion(1.2);feed((attacker?.name||playerName(attackerId))+'  ›  '+(target.name||playerName(targetId)));if(attackerId===myId){streak=attacker.streak;$('streak').textContent=streak;if(streak%3===0){overdriveTimer=6;showToast('KILL STREAK // OVERDRIVE');}}if(targetId===myId){$('deathOverlay').style.display='grid';showToast('ELIMINATED');}}
  if(targetId==='host'){player.hp=target.hp;if(targetId===myId){$('damage').style.opacity='.68';setTimeout(()=>$('damage').style.opacity='0',130);soundDamage();}}hostBroadcast({t:'combatFx',target:targetId,attacker:attackerId,x:target.x,y:target.y,z:target.z,dead:target.hp<=0,head:isHeadshot,shield:shielded});updateOnlineHud();return target.hp<=0;
}
function hostProcessShot(fromId,p){
  if(!isHost||!p||!Number.isSafeInteger(p.s)||p.s<0||!Number.isInteger(p.w)||p.w<0||p.w>=WEAPONS.length||!Array.isArray(p.d)||p.d.length!==WEAPONS[p.w].pellets||!p.d.every(v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite)))return false;
  const shooter=playerRoster.get(fromId);if(!shooter||shooter.hp<=0)return false;
  const entry=Array.from(hostConnections.values()).find(e=>e.id===fromId);const last=entry?entry.lastShotAt:0,now=clockNow(),interval=60000/(WEAPONS[p.w].rpm*(shooter.overdrive>0?1.42:1))*.88;if(entry&&now-last<Math.max(12,interval))return false;if(entry)entry.lastShotAt=now;
  const origin=v3(shooter.x,shooter.y+(shooter.crouch?1.04:1.65),shooter.z),weapon=WEAPONS[p.w];let anyHit=false,anyHead=false,anyKill=false,totalDamageHit=0;
  for(const target of playerRoster.values()){
    if(target.id===fromId||target.hp<=0)continue;let total=0,head=false;const pos=v3(target.x,target.y,target.z);
    for(const raw of p.d){const dir=v3(raw[0],raw[1],raw[2]);if(dir.lengthSq()<1e-8)continue;dir.normalize();const h=actorHit(origin,dir,pos,weapon.range,!!target.crouch);if(h&&!lineBlocked(origin,dir,h.dist)){total+=h.head?weapon.head:weapon.damage;head ||= h.head;}}
    if(total>0){anyHit=true;anyHead ||= head;totalDamageHit+=total;const killed=damageOnlinePlayer(target.id,total,fromId,head,p.w);anyKill ||= killed;if(fromId===myId){if(head)headshotFx();else hitFx();}}
  }
  if(entry?.conn?.open&&anyHit)try{entry.conn.send({t:'hitConfirm',s:p.s,hit:true,head:anyHead,killed:anyKill,damage:Math.round(totalDamageHit)});}catch(e){}
  broadcastWorld();return true;
}
function broadcastShotFx(fromId,p){hostBroadcast({t:'fx',from:fromId,s:p.s,w:p.w,d:p.d});}
function sendShot(dirs,w){if(!conn?.open)return;const packet={t:'shot',s:++shotSeq,w,d:dirs.map(v=>[v.x,v.y,v.z])};conn.send(packet);}
function showRemoteShot(p){
  const rec=remotePlayers.get(p.from);if(!rec||!rec.avatar||!rec.avatar.visible||!Array.isArray(p.d)||!p.d.length)return;const raw=p.d[0];if(!Array.isArray(raw)||raw.length!==3||!raw.every(Number.isFinite))return;
  const dir=v3(raw[0],raw[1],raw[2]);if(dir.lengthSq()<1e-8)return;dir.normalize();const fx=remoteMuzzleFx.find(x=>x.life<=0)||remoteMuzzleFx[0];if(!fx)return;
  const muzzle=rec.avatar.localToWorld(v3(.47,1.27,.49)),w=WEAPONS[p.w]||WEAPONS[0],colors=[0x7deaff,0xff984b,0x7deaff,0xffd777],color=colors[p.w]||colors[0];
  fx.group.position.copy(muzzle);fx.group.quaternion.setFromUnitVectors(v3(0,0,1),dir);fx.group.visible=true;fx.life=fx.max=p.w===3?.17:.095;fx.flare.material.color.setHex(color);fx.wide.material.color.setHex(p.w===1?0xffd2a0:color);fx.rayX.material.color.setHex(0xffefc0);fx.rayY.material.color.setHex(0xffefc0);fx.light.color.setHex(color);fx.flare.material.opacity=.88;fx.wide.material.opacity=p.w===3?.78:.62;fx.rayX.material.opacity=.86;fx.rayY.material.opacity=.86;fx.light.intensity=p.w===3?2.35:1.7;fx.group.scale.setScalar(p.w===1?1.22:p.w===2?1.08:p.w===3?1.3:.98);
  const start=muzzle.clone().addScaledVector(dir,.28),end=muzzle.clone().addScaledVector(dir,Math.min(p.w===3?48:13,w.range));tracer(start,end,color,p.w===3?.12:.05,p.w===3?.92:.76);const side=v3(-dir.z,rand(-.22,.22),dir.x).normalize();tracer(muzzle.clone(),muzzle.clone().addScaledVector(dir.clone().addScaledVector(side,.12).normalize(),rand(2,3.5)),0xffe3a2,.035,.62);spawnBurst(muzzle,color,p.w===1?10:p.w===3?18:7,p.w===1?4.2:p.w===3?7:3.1);soundRemoteShot(p.from,p.w);
}
function receiveRemoteShotFx(p){if(!p||!Number.isSafeInteger(p.s)||!p.from||!Number.isInteger(p.w)||p.w<0||p.w>=WEAPONS.length||!Array.isArray(p.d))return;const key=p.from+':'+p.s;if(seenRemoteFx.has(key))return;seenRemoteFx.add(key);if(seenRemoteFx.size>1024)seenRemoteFx.delete(seenRemoteFx.values().next().value);showRemoteShot(p);}
function updateOnlineRespawns(dt){if(!isHost||mode!=='online')return;let changed=false;for(const row of playerRoster.values()){if(row.shield>0)row.shield=Math.max(0,row.shield-dt);if(row.overdrive>0)row.overdrive=Math.max(0,row.overdrive-dt);if(row.repairLock>0)row.repairLock=Math.max(0,row.repairLock-dt);if(row.shockCooldown>0)row.shockCooldown=Math.max(0,row.shockCooldown-dt);if(row.hp<=0&&row.respawn>0){row.respawn=Math.max(0,row.respawn-dt);if(row.respawn===0){const sp=spawnPoint(row.id);row.x=sp.x;row.y=0;row.z=sp.z;row.yaw=sp.yaw;row.vx=0;row.vy=0;row.vz=0;row.hp=row.maxHp||100;row.shield=0;row.crouch=false;if(row.id==='host'&&player){player.crouch=false;player.eyeHeight=1.65;updateCrouchHud();}changed=true;}}}if(changed)updateOnlineHud();}
function activateShield(fromPickup=false){if(player.hp<=0)return;if(!fromPickup&&shieldCooldown>0)return;shieldCooldown=12;shieldVisual=Math.max(shieldVisual,3.2);soundShield();spawnBurst(player.pos.clone().add(v3(0,1,0)),0x53dfff,26,5);if(mode==='online'){if(isHost){const row=playerRoster.get(myId);if(row)row.shield=3.2;}else if(conn?.open)conn.send({t:'ability',a:'shield'});}showToast('AEGIS SHIELD // ACTIVE');}
function applyBotShockImpulse(bot,origin){
  let dx=bot.pos.x-origin.x,dz=bot.pos.z-origin.z,dist=Math.hypot(dx,dz);if(dist<.001){dx=Math.sin(bot.id*2.13);dz=Math.cos(bot.id*2.13);dist=Math.hypot(dx,dz)||1;}if(dist>18)return false;const falloff=1-dist/18,force=19+11*falloff;bot.vel.x+=(dx/dist)*force;bot.vel.z+=(dz/dist)*force;bot.vel.y=Math.max(bot.vel.y||0,15+7*falloff);bot.knockbackTime=1.05;return true;
}
function applyOnlineShockImpulse(target,origin,fromId){
  let dx=target.x-origin.x,dz=target.z-origin.z,dist=Math.hypot(dx,dz);if(dist<.001){dx=-Math.sin(target.yaw||0);dz=-Math.cos(target.yaw||0);dist=Math.hypot(dx,dz)||1;}if(dist>18)return false;const falloff=1-dist/18,force=21+13*falloff,ix=(dx/dist)*force,iz=(dz/dist)*force,vy=16+8*falloff;
  target.vx=clamp((target.vx||0)+ix,-38,38);target.vz=clamp((target.vz||0)+iz,-38,38);target.vy=Math.max(target.vy||0,vy);
  if(target.id==='host'){
    if(player&&player.hp>0){player.vel.x=clamp(player.vel.x+ix,-38,38);player.vel.z=clamp(player.vel.z+iz,-38,38);player.vel.y=Math.max(player.vel.y,vy);player.grounded=false;player.knockbackTimer=1.05;}
  }else{
    const entry=Array.from(hostConnections.values()).find(e=>e.id===target.id);if(entry?.conn?.open)try{entry.conn.send({t:'knockback',dx:ix,dz:iz,dy:vy,from:fromId});}catch(e){}
  }
  return true;
}
function activateShockwave(){
  if(player.hp<=0||shockCooldown>0)return;shockCooldown=3;shockwaveFx(player.pos,0x5cf4ff);
  if(mode==='solo'){
    for(const b of bots){if(b.alive&&Math.hypot(b.pos.x-player.pos.x,b.pos.z-player.pos.z)<18){applyBotShockImpulse(b,player.pos);damageBot(b,72,weaponIndex);}}
  }else if(isHost){
    const hostRow=playerRoster.get(myId);if(hostRow)hostRow.shockCooldown=3;
    for(const row of playerRoster.values())if(row.id!==myId&&row.hp>0&&applyOnlineShockImpulse(row,player.pos,myId))damageOnlinePlayer(row.id,48,myId,false,-1);
    hostBroadcast({t:'abilityFx',from:myId,a:'shock'},myId);broadcastWorld();
  }else if(conn?.open)conn.send({t:'ability',a:'shock'});
  showToast('SHOCKWAVE // LAUNCH');
}
function hostAbility(fromId,ability){
  if(!isHost)return;const row=playerRoster.get(fromId);if(!row||row.hp<=0)return;
  if(ability==='shield'){row.shield=3.2;if(fromId===myId)shieldVisual=3.2;return;}
  if(ability==='repair'){if(row.repairLock>0)return;row.hp=Math.min(100,row.hp+35);row.repairLock=14;return;}
  if(ability==='overdrive'){row.overdrive=Math.max(row.overdrive||0,7);return;}
  if(ability==='shock'){
    if((row.shockCooldown||0)>.02)return;row.shockCooldown=3;const pos=v3(row.x,row.y,row.z);
    shockwaveFx(pos,0x9b7dff);hostBroadcast({t:'abilityFx',from:fromId,a:'shock'},fromId);
    for(const target of playerRoster.values())if(target.id!==fromId&&target.hp>0&&applyOnlineShockImpulse(target,pos,fromId))damageOnlinePlayer(target.id,48,fromId,false,-1);
    broadcastWorld();
  }
}
function remoteRender(){
  const target=clockNow()-interpDelay;for(const [id,rec] of remotePlayers){const row=playerRoster.get(id)||rec.state;rec.avatar.visible=!!row&&row.hp>0;if(!rec.avatar.visible)continue;while(rec.samples.length>2&&rec.samples[1].at<target)rec.samples.shift();const a=rec.samples[0],b=rec.samples[1];if(a&&b&&b.at>a.at){const t=clamp((target-a.at)/(b.at-a.at),0,1);rec.avatar.position.set(THREE.MathUtils.lerp(a.x,b.x,t),THREE.MathUtils.lerp(a.y,b.y,t),THREE.MathUtils.lerp(a.z,b.z,t));rec.avatar.rotation.y=lerpAngle(a.yaw,b.yaw,t)+Math.PI;if(target>b.at&&!b.airBrake){const ahead=clamp((target-b.at)/1000,0,.07);rec.avatar.position.x+=b.vx*ahead;rec.avatar.position.z+=b.vz*ahead;}}else if(a){rec.avatar.position.set(a.x,a.y,a.z);rec.avatar.rotation.y=a.yaw+Math.PI;}else if(row){rec.avatar.position.set(row.x,row.y,row.z);rec.avatar.rotation.y=row.yaw+Math.PI;}rec.avatar.scale.y=(row?.crouch??rec.state?.crouch)?0.68:1;animateActor(rec.avatar,Math.hypot(row?.vx||0,row?.vz||0),clock.elapsedTime);}
}
function netSendState(){if(!conn?.open||!player)return;conn.send({t:'state',q:++seq,x:player.pos.x,y:player.pos.y,z:player.pos.z,yaw:player.yaw,pitch:player.pitch,vx:player.vel.x,vy:player.vel.y,vz:player.vel.z,airBrake:airBrakeActive,crouch:!!player.crouch,name:profile.name,color:profile.color,character:profile.character,bodySkin:profile.bodySkin||'standard',ts:Date.now()});}
function applyWorldPacket(p){if(!Array.isArray(p.players)||!Number.isSafeInteger(p.q)||p.q<=lastWorldSeq)return;lastWorldSeq=p.q;const rows=p.players.concat(p.self?[p.self]:[]),active=new Set(rows.map(r=>r?.id).filter(Boolean));for(const [id,rec] of remotePlayers){if(!active.has(id)){scene.remove(rec.avatar);disposeActor(rec.avatar);remotePlayers.delete(id);}}for(const id of playerRoster.keys())if(!active.has(id))playerRoster.delete(id);for(const row of rows){if(!row||typeof row.id!=='string')continue;playerRoster.set(row.id,{...row});if(row.id!==myId)pushRemoteState(row);}if(Number.isFinite(p.time))matchTime=p.time;if(p.self)updateOnlineHud();}
function handleHostPacket(entry,p){if(!p||typeof p.t!=='string')return;const row=playerRoster.get(entry.id);if(!row)return;
  if(p.t==='state'){
    if(!Number.isSafeInteger(p.q)||p.q<=entry.stateSeq)return;entry.stateSeq=p.q;const stateNow=clockNow();if(stateNow-(entry.lastStateAt||0)<14||row.hp<=0)return;entry.lastStateAt=stateNow;
    const worldLimit=48*stageScale;row.x=clamp(Number(p.x)||0,-worldLimit,worldLimit);row.y=clamp(Number(p.y)||0,0,28);row.z=clamp(Number(p.z)||0,-worldLimit,worldLimit);row.yaw=Number.isFinite(p.yaw)?p.yaw:row.yaw;row.pitch=clamp(Number(p.pitch)||0,-1.42,1.42);row.crouch=!!p.crouch;if(typeof p.name==='string')row.name=p.name.slice(0,16);if(typeof p.color==='string'&&/^#[0-9a-fA-F]{6}$/.test(p.color))row.color=p.color;if(['vanguard','scout','heavy','medic'].includes(p.character)&&p.character!==row.character){const prior=row.maxHp||100,next=CHARACTER_DEFS[p.character]?.hp||100;row.hp=clamp((row.hp/prior)*next,0,next);row.maxHp=next;row.character=p.character;}if(['standard','urban','jungle','carbon'].includes(p.bodySkin))row.bodySkin=p.bodySkin;ensureRemotePlayer(row.id,row);row.vx=clamp(Number(p.vx)||0,-38,38);row.vy=clamp(Number(p.vy)||0,-35,35);row.vz=clamp(Number(p.vz)||0,-38,38);row.airBrake=!!p.airBrake;row.q=p.q;pushRemoteState(row);
  }else if(p.t==='shot'){const key=entry.id+':'+p.s;if(seenShots.has(key))return;seenShots.add(key);if(seenShots.size>1024)seenShots.delete(seenShots.values().next().value);if(hostProcessShot(entry.id,p)){showRemoteShot({from:entry.id,...p});broadcastShotFx(entry.id,p);}}
  else if(p.t==='ability')hostAbility(entry.id,p.a);
  else if(p.t==='ping'){if(p.k==='q')entry.conn.send({t:'ping',k:'a',id:p.id});}
}
function applyLocalShockImpulse(p){if(!player||player.hp<=0)return;stopAirBrake(false);const dx=clamp(Number(p.dx)||0,-36,36),dz=clamp(Number(p.dz)||0,-36,36),dy=clamp(Number(p.dy)||0,0,26);player.vel.x=clamp(player.vel.x+dx,-40,40);player.vel.z=clamp(player.vel.z+dz,-40,40);player.vel.y=Math.max(player.vel.y,dy);player.grounded=false;player.knockbackTimer=1.05;}
function onGuestData(p){if(!p||typeof p.t!=='string')return;
  if(p.t==='welcome'){myId=p.id;isHost=false;if(['arena','jungle','city'].includes(p.map))selectedMap=p.map;if(!running||mode!=='online')startGame('online');if(Array.isArray(p.players)){for(const row of p.players)playerRoster.set(row.id,{...row});}setNetStatus('接続完了。最大6人のフリー・フォー・オール');showToast('JOINED // '+myId.toUpperCase());return;}
  if(p.t==='reject'){setNetStatus(p.reason==='ROOM_FULL'?'ルーム満員です。最大6人です。':'参加できませんでした。');closePeer();return;}
  if(p.t==='world'){applyWorldPacket(p);return;}
  if(p.t==='matchEnd'){finishMatch(p.winner,p.title||'MATCH COMPLETE',p.subtitle||p.title||'RESULT CONFIRMED');return;}
  if(p.t==='killStreak'){showKillStreakAnnouncement(p.name,p.streak);return;}
  if(p.t==='matchRestart'){if(['arena','jungle','city'].includes(p.map))selectedMap=p.map;isHost=false;startGame('online');showToast('NEW ROUND // SAME ROOM');return;}
  if(p.t==='knockback'){applyLocalShockImpulse(p);return;}
  if(p.t==='fx'){receiveRemoteShotFx(p);return;}
  if(p.t==='abilityFx'){const rec=remotePlayers.get(p.from);if(rec)shockwaveFx(rec.avatar.position,0x9b7dff);return;}
  if(p.t==='combatFx'){const pos=v3(Number(p.x)||0,(Number(p.y)||0)+1,Number(p.z)||0);if(p.dead){shockwaveFx(pos,0xff4c9a);spawnBurst(pos,0xfff0b0,34,12);feed(playerName(p.attacker)+'  ›  '+playerName(p.target));}else{spawnBurst(pos,p.head?0xffe27a:p.shield?0x55eaff:0x79f7ff,p.head?22:14,p.head?7:5);if(p.head){if(p.attacker!==myId)soundHit(true,false);}else if(p.shield)soundShieldImpact();else if(p.attacker!==myId)soundHit(false,false);}if(p.target===myId){$('damage').style.opacity='.68';setTimeout(()=>$('damage').style.opacity='0',130);soundDamage();if(player.hp<28)$('lowHealth').classList.add('active');}if(p.dead&&p.target===myId){$('deathOverlay').style.display='grid';}return;}
  if(p.t==='hitConfirm'){if(p.hit){if(p.head)headshotFx();else hitFx();if(p.killed)showToast('ELIMINATION CONFIRMED');}return;}
  if(p.t==='ping'){if(p.k==='q'&&conn?.open)conn.send({t:'ping',k:'a',id:p.id});else if(p.k==='a'&&p.id===pingSent){pingMs=Math.round(clockNow()-p.id);$('ping').textContent=pingMs+' MS';}}
}
function updateNet(dt){if(mode!=='online')return;netTimer+=dt;if(netTimer>=1/netHz){netTimer=0;if(isHost){syncHostLocalRow();broadcastWorld();}else netSendState();}
  if(!isHost&&conn?.open&&clockNow()-pingSent>1800){pingSent=clockNow();conn.send({t:'ping',k:'q',id:pingSent});}remoteRender();
}
function lerpAngle(a,b,t){let d=((b-a+Math.PI*3)%(Math.PI*2))-Math.PI;return a+d*t;}
function updateWeaponHud(){const w=WEAPONS[weaponIndex];$('mag').textContent=ammo;$('reserve').textContent=reserve;$('weaponName').textContent=w.name;$('ammoSub').textContent=weaponIndex===3?`BOLT ACTION // ONE SHOT KILL // ${w.range}M`:`${w.auto?'FULL AUTO':'SEMI AUTO'} // ${w.rpm} RPM // ${w.range}M`;}
function switchWeapon(i){if(i<0||i>=WEAPONS.length||i===weaponIndex||reloadTimer>0||player.hp<=0)return;setSniperAiming(false);soundSwitch();weaponAmmo[weaponIndex]=ammo;weaponReserve[weaponIndex]=reserve;weaponIndex=i;semiFired=false;ammo=weaponAmmo[i];reserve=weaponReserve[i];fireTimer=0;const g=camera.userData.weapon,parts=camera.userData.weaponParts;if(g){const scales=[[1,1,1],[1.18,1.08,1.08],[.9,.94,.92],[1.02,1.04,1.15]];g.scale.set(...scales[i]);if(parts){parts.sniperKit.visible=i===3;parts.side.material.color.setHex([0x59f5ff,0xffb65e,0x9a9cff,0xffd777][i]);parts.stripe.material.color.setHex([0xff398e,0xff4d68,0x55d8ff,0xffe9a6][i]);}}updateWeaponHud();showToast(WEAPONS[i].name+' EQUIPPED');}
function updateAbilityHud(){[['shieldState',shieldCooldown],['shockState',shockCooldown]].forEach(([id,t])=>{$(id).textContent=t>0?t.toFixed(1)+'s':'READY';$(id).parentElement.classList.toggle('cool',t>0);});$('shockAbility').disabled=shockCooldown>0.05;const brake=$('airBrakeAbility');$('airBrakeState').textContent=airBrakeActive?'HOLD '+Math.max(0,2-airBrakeElapsed).toFixed(1)+'s':airBrakeCooldown>0?airBrakeCooldown.toFixed(1)+'s':'READY';brake.classList.toggle('active',airBrakeActive);brake.classList.toggle('cool',!airBrakeActive&&airBrakeCooldown>0);$('jetpackState').textContent=jetpackCooldown>0?jetpackCooldown.toFixed(1)+'s':jetpackCharges+'/2';$('jetpackAbility').classList.toggle('cool',jetpackCooldown>0);}
function updateHud(dt){
  // Cooldowns must tick on every simulation step, not only on throttled HUD refreshes.
  if(shieldCooldown>0)shieldCooldown=Math.max(0,shieldCooldown-dt);
  if(shockCooldown>0)shockCooldown=Math.max(0,shockCooldown-dt);
  if(overdriveTimer>0)overdriveTimer=Math.max(0,overdriveTimer-dt);
  if(toastTimer>0){toastTimer-=dt;if(toastTimer<=0)$('toast').classList.remove('show');}
  uiTimer+=dt;if(uiTimer<.08)return;uiTimer=0;
  if(mode==='solo'){$('hp').textContent=Math.ceil(player.hp);$('hpbar').style.width=(player.hp/(CHARACTER_DEFS[profile.character]?.hp||100)*100)+'%';$('lowHealth').classList.toggle('active',player.hp>0&&player.hp<28);$('deathOverlay').style.display=player.hp<=0?'grid':'none';}
  else{const row=playerRoster.get(myId);if(row){$('hp').textContent=Math.ceil(row.hp);$('hpbar').style.width=((row.hp/(row.maxHp||100))*100)+'%';$('kills').textContent=String(row.kills||0).padStart(2,'0');}}
  $('mag').textContent=ammo;$('reserve').textContent=reserve;const secs=Math.max(0,Math.ceil(matchTime));$('timer').textContent=String(Math.floor(secs/60)).padStart(2,'0')+':'+String(secs%60).padStart(2,'0');updateAbilityHud();
}

function updateEffects(dt){
  if(fireTimer>0)fireTimer=Math.max(0,fireTimer-dt);
  if(jetpackBoostTimer>0)jetpackBoostTimer=Math.max(0,jetpackBoostTimer-dt);
  if(jetpackCooldown>0){jetpackCooldown=Math.max(0,jetpackCooldown-dt);if(jetpackCooldown===0)jetpackCharges=2;}
  if(jetpackFxTimer>0){jetpackFxTimer=Math.max(0,jetpackFxTimer-dt);if(jetpackFxTimer===0)$('jetpackFlash').classList.remove('active');}
  if(jetpackBoostTimer>0){jetpackTrailTimer-=dt;if(jetpackTrailTimer<=0){jetpackTrailTimer=.065;const forward=getForward(player.yaw);const at=v3(player.pos.x-forward.x*.55,player.pos.y+.22,player.pos.z-forward.z*.55);spawnBurst(at,0x6deeff,5,3.5);}}

  const localFx=camera?.userData?.localMuzzleFx;if(localFx?.life>0){localFx.life=Math.max(0,localFx.life-dt);const k=localFx.life/localFx.max;localFx.parts.forEach((part,i)=>part.material.opacity=k*(i===0?.98:i===1?.92:.82));localFx.light.intensity=(weaponIndex===1?2.2:weaponIndex===3?2.5:1.4)*k;localFx.group.scale.multiplyScalar(1+dt*1.8);if(localFx.life===0){localFx.group.visible=false;localFx.light.intensity=0;}}
  for(const fx of remoteMuzzleFx)if(fx.life>0){fx.life=Math.max(0,fx.life-dt);const k=fx.life/fx.max;fx.flare.material.opacity=.76*k;fx.wide.material.opacity=.58*k;fx.rayX.material.opacity=.78*k;fx.rayY.material.opacity=.78*k;fx.light.intensity=1.65*k;fx.group.scale.setScalar(.88+(1-k)*.24);if(fx.life===0)fx.group.visible=false;}
  for(const p of particlePool)if(p.life>0){p.life-=dt;p.vel.y-=7.5*dt;p.vel.multiplyScalar(p.drag);p.mesh.position.addScaledVector(p.vel,dt);const k=Math.max(0,p.life/p.max);p.mesh.material.opacity=k;p.mesh.scale.setScalar((.45+k)*1.25);if(p.life<=0)p.mesh.visible=false;}
  for(const shell of shellCasings)if(shell.life>0){shell.life-=dt;shell.vel.y-=19*dt;shell.vel.multiplyScalar(Math.exp(-.22*dt));shell.mesh.position.addScaledVector(shell.vel,dt);shell.mesh.rotation.x+=shell.spin.x*dt;shell.mesh.rotation.y+=shell.spin.y*dt;shell.mesh.rotation.z+=shell.spin.z*dt;if(shell.mesh.position.y<.055){shell.mesh.position.y=.055;shell.vel.y=Math.abs(shell.vel.y)*.25;shell.vel.x*=.72;shell.vel.z*=.72;}if(shell.life<=0)shell.mesh.visible=false;}
  for(const ring of impactRings){ring.life+=dt;const t=clamp(ring.life/ring.max,0,1);ring.mesh.scale.setScalar(.45+t*2.2);ring.mesh.material.opacity=(1-t)*.86;}for(let i=impactRings.length-1;i>=0;i--){const r=impactRings[i];if(r.life>=r.max){scene.remove(r.mesh);r.mesh.geometry.dispose();r.mesh.material.dispose();impactRings.splice(i,1);}}
  for(const pad of jumpPads)pad.ring.rotation.y+=dt*.7;updatePickups(dt);
  for(let i=shockWaves.length-1;i>=0;i--){const w=shockWaves[i];w.life+=dt;const t=clamp(w.life/w.max,0,1);w.mesh.scale.setScalar(1+t*26);w.mesh.material.opacity=(1-t)*.92;if(t>=1){scene.remove(w.mesh);w.mesh.geometry.dispose();w.mesh.material.dispose();shockWaves.splice(i,1);}}
  for(const t of tracers)if(t.life>0){t.life-=dt;if(t.life<=0)t.line.visible=false;}
}
function finishMatch(winner=null,title='MATCH COMPLETE',subtitle='RESULT CONFIRMED'){
  if(gameOver)return;
  gameOver=true;matchTime=0;mouseDown=false;padFire=false;semiFired=false;stopAirBrake(true);setSniperAiming(false);
  const won=winner===myId||(mode==='solo'&&winner==='YOU');
  $('killTitle').textContent=won?'VICTORY':(title||'MATCH OVER');$('killSub').textContent=subtitle||title||'MATCH COMPLETE';
  $('killBanner').classList.remove('show');void $('killBanner').offsetWidth;$('killBanner').classList.add('show');
  $('matchEndTitle').textContent=won?'VICTORY':(title||'MATCH COMPLETE');$('matchEndSub').textContent=subtitle||'RESULT CONFIRMED';
  $('matchEndMessage').textContent=mode==='online'?(isHost?'このルームは維持されています。ホストが次のラウンドを開始できます。':'ルームに接続したままです。ホストが次のラウンドを開始するまで待機してください。'):'同じ設定で次のラウンドを開始できます。';
  $('rematchBtn').disabled=mode==='online'&&!isHost;$('rematchBtn').textContent=mode==='online'?(isHost?'START NEXT ROUND // SAME ROOM':'WAITING FOR HOST'):'PLAY AGAIN';
  $('matchEndOverlay').style.display='grid';$('pause').style.display='none';showToast(won?'VICTORY':(title||'MATCH COMPLETE'));
  document.exitPointerLock?.();
  if(mode==='online'&&isHost){hostBroadcast({t:'matchEnd',winner,title,subtitle});broadcastWorld();}
}
function simulate(dt){if(!running||gameOver)return;matchTime-=dt;if(matchTime<=0){matchTime=0;if(mode==='solo'||isHost)finishMatch(null,'MATCH COMPLETE','TIME LIMIT');}if(gameOver)return;
  if(mode==='online'&&isHost)updateOnlineRespawns(dt);pollGamepad(dt);updatePlayer(dt);if(mode==='solo')updateBots(dt);updateReload(dt);if((mouseDown||padFire)&&ammo>0&&reloadTimer<=0&&player.hp>0)fire();updateEffects(dt);updateNet(dt);updateHud(dt);
  if(player.hp>0&&player.grounded&&Math.hypot(player.vel.x,player.vel.z)>3){footstepClock-=dt;if(footstepClock<=0){footstepClock=.42;playFootstep();}}
}
function loop(now){if(!running){loopActive=false;return;}const cap=Number(profile.fpsLimit)||0;if(cap>0&&lastRenderAt&&now-lastRenderAt<1000/cap-.35){requestAnimationFrame(loop);return;}lastRenderAt=now;const elapsed=Math.min(.05,(now-lastFrame)/1000);lastFrame=now;accumulator+=elapsed;let steps=0;while(accumulator>=fixedDt&&steps<4){simulate(fixedDt);accumulator-=fixedDt;steps++;}if(steps===4)accumulator=0;renderer.render(scene,camera);requestAnimationFrame(loop);}
function pauseGame(){if(!running||gameOver)return;stopAirBrake(true);if(document.pointerLockElement===canvas){document.exitPointerLock?.();$('pause').style.display='grid';mouseDown=false;}}
function resume(){if(running&&!gameOver){$('pause').style.display='none';canvas.requestPointerLock?.();audio();}}

// Input: pointer lock and local-first mouse look.
document.addEventListener('pointerlockchange',()=>{pointerLocked=document.pointerLockElement===canvas;if(!pointerLocked){setSniperAiming(false);}if(!pointerLocked&&running&&!gameOver&&$('pause').style.display!=='grid'&&$('menu').style.display==='none'){ $('pause').style.display='grid';mouseDown=false;semiFired=false;}});
document.addEventListener('mousemove',e=>{if(!running||!pointerLocked)return;const sens=sniperAiming?profile.sniperSensitivity:profile.sensitivity;player.yaw-=e.movementX*sens;player.pitch=clamp(player.pitch-e.movementY*(sens*.844),-1.42,1.42);camera.rotation.set(player.pitch,player.yaw,0,'YXZ');});
window.addEventListener('keydown',e=>{keys[e.code]=true;if(['Space','ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(e.code))e.preventDefault();if(e.code==='Space'&&!e.repeat){const now=clockNow();if(lastSpaceTapAt&&now-lastSpaceTapAt<=320)jetpackPending=true;lastSpaceTapAt=now;}if(e.code==='KeyR')startReload();if(e.code==='Digit1')switchWeapon(0);if(e.code==='Digit2')switchWeapon(1);if(e.code==='Digit3')switchWeapon(2);if(e.code==='Digit4')switchWeapon(3);if(e.code==='KeyC'&&!e.repeat)toggleCrouch();if(e.code==='KeyQ'&&!e.repeat)activateShield();if(e.code==='KeyF'&&!e.repeat)activateShockwave();if(e.code==='KeyE'&&!e.repeat)startAirBrake();if(e.code==='Escape'&&running&&pointerLocked)pauseGame();});window.addEventListener('keyup',e=>{keys[e.code]=false;if(e.code==='KeyE')stopAirBrake(true);});
canvas.addEventListener('mousedown',e=>{if(e.button===0){if(running&&!pointerLocked){canvas.requestPointerLock?.();return;}mouseDown=true;semiFired=false;audio();}if(e.button===2){e.preventDefault();if(running&&pointerLocked){audio();if(weaponIndex===3)setSniperAiming(true);else activateShockwave();}}});window.addEventListener('mouseup',e=>{if(e.button===0){mouseDown=false;semiFired=false;}if(e.button===2)setSniperAiming(false);});canvas.addEventListener('contextmenu',e=>e.preventDefault());
$('resumeBtn').onclick=resume;$('exitBtn').onclick=exitToMenu;$('rematchBtn').onclick=startNextRound;$('matchExitBtn').onclick=exitToMenu;$('shockAbility').addEventListener('click',e=>{e.preventDefault();audio();activateShockwave();});$('crouchBtn').addEventListener('click',e=>{e.preventDefault();toggleCrouch();});$('sniperBtn').addEventListener('click',e=>{e.preventDefault();toggleTouchSniper();});

// Minimal touch controls. Keyboard/mouse remain the primary input path.
let touchMove={x:0,y:0},touchJump=false,joyPointer=null,lastSprint=false;const joy=$('joy'),stick=$('stick');joy.addEventListener('pointerdown',e=>{joyPointer=e.pointerId;joy.setPointerCapture(e.pointerId);moveJoy(e);});joy.addEventListener('pointermove',e=>{if(e.pointerId===joyPointer)moveJoy(e);});function moveJoy(e){const r=joy.getBoundingClientRect(),dx=e.clientX-(r.left+r.width/2),dy=e.clientY-(r.top+r.height/2),m=Math.min(1,Math.hypot(dx,dy)/42);const ang=Math.atan2(dy,dx);touchMove.x=Math.cos(ang)*m;touchMove.y=-Math.sin(ang)*m;stick.style.transform=`translate(${touchMove.x*35}px,${-touchMove.y*35}px)`;}function endJoy(){joyPointer=null;touchMove={x:0,y:0};stick.style.transform='';}joy.addEventListener('pointerup',endJoy);joy.addEventListener('pointercancel',endJoy);$('fireBtn').addEventListener('pointerdown',e=>{e.preventDefault();mouseDown=true;semiFired=false;});$('fireBtn').addEventListener('pointerup',()=>{mouseDown=false;semiFired=false;});$('fireBtn').addEventListener('pointercancel',()=>{mouseDown=false;semiFired=false;});$('jumpBtn').addEventListener('pointerdown',()=>touchJump=true);$('reloadBtn').addEventListener('pointerdown',startReload);$('shieldBtn').addEventListener('pointerdown',e=>{e.preventDefault();audio();activateShield();});$('shockBtn').addEventListener('pointerdown',e=>{e.preventDefault();audio();activateShockwave();});
// Touch look: drag on the right half of the screen.
let lookTouch=null,lastTouchX=0,lastTouchY=0;canvas.addEventListener('touchstart',e=>{for(const t of e.changedTouches){if(t.clientX>innerWidth*.42){lookTouch=t.identifier;lastTouchX=t.clientX;lastTouchY=t.clientY;}}},{passive:true});canvas.addEventListener('touchmove',e=>{for(const t of e.changedTouches){if(t.identifier===lookTouch&&running){const sens=sniperAiming?profile.sniperSensitivity:profile.sensitivity;player.yaw-=(t.clientX-lastTouchX)*(sens/ .75);player.pitch=clamp(player.pitch-(t.clientY-lastTouchY)*(sens/ .9),-1.42,1.42);lastTouchX=t.clientX;lastTouchY=t.clientY;}}},{passive:true});canvas.addEventListener('touchend',e=>{for(const t of e.changedTouches)if(t.identifier===lookTouch)lookTouch=null;},{passive:true});

function renderHub(tab='settings'){
  document.querySelectorAll('.hub-tab').forEach(b=>b.classList.toggle('active',b.dataset.tab===tab));
  const body=$('hubBody');if(!body)return;
  $('hubHeading').textContent=tab==='profile'?'OPERATIVE PROFILE':'CONTROL SETTINGS';
  if(tab==='profile'){
    const classOptions=Object.entries(CHARACTER_DEFS).map(([id,v])=>`<option value="${id}" ${profile.character===id?'selected':''}>${v.name} / ${v.label} / HP ${v.hp}</option>`).join('');
    body.innerHTML=`<div class="hub-grid"><div class="hub-card"><h3>OPERATOR IDENTITY</h3><div class="hub-row"><label>CALLSIGN</label><input class="hub-input" id="profileName" maxlength="16" value="${escapeHtml(profile.name)}"></div><div class="hub-row"><label>CLASS</label><select class="hub-select" id="characterSelect">${classOptions}</select></div><div class="hub-row"><label>BODY FINISH</label><select class="hub-select" id="bodySkin"><option value="standard" ${profile.bodySkin==='standard'?'selected':''}>TACTICAL</option><option value="urban" ${profile.bodySkin==='urban'?'selected':''}>URBAN</option><option value="jungle" ${profile.bodySkin==='jungle'?'selected':''}>JUNGLE</option><option value="carbon" ${profile.bodySkin==='carbon'?'selected':''}>CARBON</option></select></div><p class="hub-muted">CLASS affects movement speed and maximum HP. Your callsign, color and character are shown to other players.</p><button class="hub-btn primary" id="saveProfileBtn">SAVE OPERATIVE</button></div><div class="hub-card"><h3>PLAYER COLOR</h3><div class="swatches">${COLOR_OPTIONS.map(c=>`<button class="swatch ${profile.color===c?'selected':''}" data-color="${c}" style="background:${c}" title="${c}"></button>`).join('')}</div></div></div>`;
    body.querySelectorAll('[data-color]').forEach(b=>b.onclick=()=>{profile.color=b.dataset.color;saveProfile();renderHub('profile');});
    $('saveProfileBtn').onclick=()=>{profile.name=($('profileName').value.trim().slice(0,16)||'OPERATOR').replace(/[<>]/g,'');profile.character=$('characterSelect').value;profile.bodySkin=$('bodySkin').value;saveProfile();renderHub('profile');showToast('OPERATIVE SAVED');};
    return;
  }
  body.innerHTML=`<div class="hub-grid"><div class="hub-card"><h3>AIM SENSITIVITY</h3><div class="hub-row"><label>GENERAL</label><input id="sensRange" type="range" min="0.0007" max="0.006" step="0.00005" value="${profile.sensitivity}"></div><div id="sensValue">${profile.sensitivity.toFixed(5)}</div><div class="hub-row"><label>SNIPER 4X</label><input id="sniperSensRange" type="range" min="0.00015" max="0.003" step="0.00005" value="${profile.sniperSensitivity}"></div><div id="sniperSensValue">${profile.sniperSensitivity.toFixed(5)}</div><p class="hub-muted">SNIPER sensitivity is independent from general mouse, touch and gamepad look sensitivity.</p></div><div class="hub-card"><h3>GAME SETTINGS</h3><div class="hub-row"><label>ARENA</label><select class="hub-select" id="mapSelect"><option value="arena" ${selectedMap==='arena'?'selected':''}>NEON ARENA</option><option value="jungle" ${selectedMap==='jungle'?'selected':''}>JADE JUNGLE</option><option value="city" ${selectedMap==='city'?'selected':''}>NIGHT CITY</option></select></div><div class="hub-row"><label>MASTER VOLUME</label><input id="volumeRange" type="range" min="0" max="100" value="${profile.volume}"></div><div id="volumeValue">${profile.volume}%</div><div class="hub-row"><label>QUALITY</label><select class="hub-select" id="qualitySelect"><option value="low" ${profile.quality==='low'?'selected':''}>LOW</option><option value="medium" ${profile.quality==='medium'?'selected':''}>MEDIUM</option><option value="high" ${profile.quality==='high'?'selected':''}>HIGH</option><option value="ultra" ${profile.quality==='ultra'?'selected':''}>ULTRA</option></select></div><div class="hub-row"><label>FPS LIMIT</label><select class="hub-select" id="fpsSelect">${[[0,'UNLOCKED'],[60,'60 FPS'],[120,'120 FPS'],[144,'144 FPS'],[240,'240 FPS']].map(([v,n])=>`<option value="${v}" ${Number(profile.fpsLimit)===v?'selected':''}>${n}</option>`).join('')}</select></div><button class="hub-btn primary" id="applySettingsBtn">APPLY SETTINGS</button></div></div>`;
  $('sensRange').oninput=e=>$('sensValue').textContent=Number(e.target.value).toFixed(5);
  $('sniperSensRange').oninput=e=>$('sniperSensValue').textContent=Number(e.target.value).toFixed(5);
  $('volumeRange').oninput=e=>{profile.volume=clamp(Number(e.target.value),0,100);$('volumeValue').textContent=profile.volume+'%';applyMasterVolume();};$('volumeRange').onchange=()=>saveProfile();
  $('applySettingsBtn').onclick=()=>{
    const nextMap=$('mapSelect').value;profile.sensitivity=Number($('sensRange').value);profile.sniperSensitivity=Number($('sniperSensRange').value);profile.volume=clamp(Number($('volumeRange').value),0,100);applyMasterVolume();profile.quality=$('qualitySelect').value;profile.fpsLimit=Number($('fpsSelect').value);profile.selectedMap=nextMap;saveProfile();
    if(selectedMap!==nextMap){selectedMap=nextMap;activeMap=nextMap;if(renderer&&!running){rebuildCurrentMap();builtMap=nextMap;}}
    applyGraphicsSettings();showToast('SETTINGS APPLIED');
  };
}
function escapeHtml(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
function openHub(tab='profile'){$('hub').style.display='block';renderHub(tab);}
$('hubBtn').onclick=()=>openHub('settings');$('hubClose').onclick=()=>$('hub').style.display='none';document.querySelectorAll('.hub-tab').forEach(b=>b.addEventListener('click',()=>renderHub(b.dataset.tab)));
$('hub').addEventListener('click',e=>{if(e.target===$('hub'))$('hub').style.display='none';});
// PeerJS room setup. Reliable small packets preserve discrete shot/damage events;
// 30 Hz state snapshots are sequence-checked and remote rendering interpolates them.
function setNetStatus(s){$('netStatus').textContent=s;}
function closePeer(){try{for(const entry of hostConnections.values())entry.conn?.close();hostConnections.clear();pendingPeers.clear();conn?.close();peer?.destroy();}catch(e){}for(const rec of remotePlayers.values()){scene?.remove(rec.avatar);disposeActor(rec.avatar);}remotePlayers.clear();conn=null;peer=null;roomCode='';playerRoster.clear();myId='host';lastWorldSeq=0;}
function onHostConnection(c){
  if(hostConnections.size+pendingPeers.size>=PLAYER_LIMIT-1){c.on('open',()=>{try{c.send({t:'reject',reason:'ROOM_FULL'});}catch(e){}setTimeout(()=>c.close(),120);});return;}
  pendingPeers.add(c.peer);
  c.on('open',()=>{
    pendingPeers.delete(c.peer);const occupied=new Set(Array.from(hostConnections.values(),e=>e.id));let slot=1;while(occupied.has('p'+slot)&&slot<PLAYER_LIMIT)slot++;const id='p'+slot;nextPlayerNumber=Math.max(nextPlayerNumber,slot+1);const entry={id,conn:c,stateSeq:-1,lastShotAt:0,lastStateAt:0};hostConnections.set(c.peer,entry);
    if(!running||mode!=='online'){isHost=true;myId='host';startGame('online');}
    const row=makePlayerRow(id);playerRoster.set(id,row);ensureRemotePlayer(id,row);
    c.send({t:'welcome',id,players:serializeWorld(),map:activeMap});if(gameOver)c.send({t:'matchEnd',winner:null,title:'MATCH COMPLETE',subtitle:'WAITING FOR NEXT ROUND'});setNetStatus('ROOM '+roomCode+' // '+(hostConnections.size+1)+'/6 OPERATORS');$('roomLabel').textContent='ROOM '+roomCode;showToast(id.toUpperCase()+' JOINED');broadcastWorld();
  });
  c.on('data',p=>{const entry=hostConnections.get(c.peer);if(entry)handleHostPacket(entry,p);});
  c.on('close',()=>{pendingPeers.delete(c.peer);const entry=hostConnections.get(c.peer);if(!entry)return;hostConnections.delete(c.peer);playerRoster.delete(entry.id);const rec=remotePlayers.get(entry.id);if(rec){scene?.remove(rec.avatar);disposeActor(rec.avatar);remotePlayers.delete(entry.id);}setNetStatus('PLAYER LEFT // '+(hostConnections.size+1)+'/6');$('roomLabel').textContent='ROOM '+roomCode+' // '+(hostConnections.size+1)+'/6';broadcastWorld();renderScoreboard();});
  c.on('error',e=>setNetStatus('通信エラー: '+e));
}
function onGuestConnection(c){conn=c;c.on('open',()=>setNetStatus('ルームに接続。ホストから参加情報を受信中...'));c.on('data',onGuestData);c.on('close',()=>{if(running&&mode==='online'){showToast('HOST CONNECTION LOST');$('ping').textContent='--';}});c.on('error',e=>setNetStatus('通信エラー: '+e));}
$('soloBtn').onclick=()=>{closePeer();isHost=true;myId='host';startGame('solo');};
$('hostBtn').onclick=()=>{
  audio();if(!window.Peer){setNetStatus('PeerJSを読み込めません。CDN接続を確認してください。');return;}closePeer();isHost=true;myId='host';nextPlayerNumber=1;const chars='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';roomCode=Array.from({length:6},()=>chars[Math.floor(Math.random()*chars.length)]).join('');setNetStatus('ROOM '+roomCode+' を作成中... 最大6人');peer=new Peer('slopshooter-'+roomCode,{debug:0});peer.on('open',()=>{setNetStatus('ROOM CODE: '+roomCode+' // 参加者を待っています 1/6');showToast('ROOM '+roomCode+' CREATED');});peer.on('connection',onHostConnection);peer.on('error',e=>setNetStatus('接続エラー: '+e.type));
};
$('joinBtn').onclick=()=>{
  audio();const code=$('joinCode').value.trim().toUpperCase();if(!/^[A-Z0-9]{6}$/.test(code)){setNetStatus('6文字のルームコードを入力してください。');return;}if(!window.Peer){setNetStatus('PeerJSを読み込めません。CDN接続を確認してください。');return;}closePeer();isHost=false;setNetStatus('ROOM '+code+' に接続中...');peer=new Peer(undefined,{debug:0});peer.on('open',()=>{audio();const c=peer.connect('slopshooter-'+code,{reliable:true,serialization:'json'});onGuestConnection(c);});peer.on('error',e=>setNetStatus('接続エラー: '+e.type+'。コードを確認してください。'));
};
$('joinCode').addEventListener('keydown',e=>{if(e.key==='Enter')$('joinBtn').click();});

// If the tab returns from background, reset delta to avoid physics jumps.
document.addEventListener('visibilitychange',()=>{if(document.hidden){keys.KeyE=false;keys.Space=false;jetpackPending=false;stopAirBrake(true);}else{lastFrame=clockNow();accumulator=0;}});window.addEventListener('blur',()=>{keys.KeyE=false;keys.Space=false;jetpackPending=false;stopAirBrake(true);});
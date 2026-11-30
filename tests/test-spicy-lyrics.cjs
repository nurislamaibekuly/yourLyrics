'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const {test} = require('node:test');
const root = path.resolve(__dirname, '..');
const source = fs.readFileSync(path.join(root, 'src/main/lyrics/index.js'), 'utf8');
const parser = fs.readFileSync(path.join(root, 'src/renderer/lyrics/parsers.js'), 'utf8');
const parse = import(`data:text/javascript;base64,${Buffer.from(parser).toString('base64')}`);
const id = 'a'.repeat(22);
const otherId = 'b'.repeat(22);
const track = {title:'Example',artist:'Artist',album:'Album',durationSeconds:200};
const candidate = {id,title:track.title,artists:[track.artist],album:track.album,duration:200,tier:'exact'};
const contributor = (name, id) => ({id,username:name,url:`https://spicylyrics.org/uid/${id}`});
const body = {
  Type:'Syllable',id,source:'spicy_lyrics',SongWriters:['Writer','Writer'],
  UploadAttribution:{Maker:contributor('Sync Maker','123'),Uploader:contributor('Uploader','456')},
  Content:[{Type:'Vocal',OppositeAligned:true,Lead:{StartTime:1.125,EndTime:4.75,Syllables:[
    {Text:'Hel',StartTime:1.125,EndTime:1.5,IsPartOfWord:true},
    {Text:'lo',StartTime:1.5,EndTime:2,IsPartOfWord:false},
    {Text:'there',StartTime:2.75,EndTime:4.75,IsPartOfWord:false}
  ]},Background:[{StartTime:.75,EndTime:1.5,Syllables:[{Text:'Oh',StartTime:.75,EndTime:1.5}]},
    {StartTime:4,EndTime:5.5,Syllables:[{Text:'Ah',StartTime:4,EndTime:5.5}]}]}]
};
const envelope = value => ({Body:value,Status:200,Type:'object'});
const json = value => new Response(JSON.stringify(value), {headers:{'content-type':'application/json'}});
const clone = value => JSON.parse(JSON.stringify(value));
function harness({search=[candidate], lyrics=body, route, community=null, unison=null, fallback={text:'[00:01]Fallback',format:'lrc',source:'lrclib'}, persisted}={}) {
  const calls=[], order=[], writes=[];
  const module={exports:{}};
  const context={module,URL,URLSearchParams,Buffer,AbortSignal,console:{log(){},warn(){}},process:{pid:1},
    fixture:{community,unison,fallback,order},
    fetch:async (value,options)=>{
      const url=new URL(value);calls.push({url,options});order.push(url.pathname);
      const special=await route?.(url,options);if(special) return special;
      if(url.pathname==='/v1/tracks/search')return json(envelope({results:search}));
      if(url.pathname.startsWith('/v1/lyrics/'))return json(envelope(lyrics));
      return new Response('',{status:404});
    },
    require(name){
      if(name==='electron')return {app:{getPath:()=>'/fixture'}};
      if(name==='../media/now-playing')return {getNowPlaying:()=>track};
      if(name==='node:fs/promises')return {
        stat:async()=>({isFile:()=>true,size:1000}),
        readFile:async()=>{if(!persisted)throw new Error('no cache');return JSON.stringify(persisted);},
        mkdir:async()=>{},writeFile:async(_file,text)=>writes.push(JSON.parse(text)),rename:async()=>{},rm:async()=>{}
      };
      return require(name);
    }};
  vm.runInNewContext(source+`
    resolveLyricsFlowTrack = async()=>({candidate:{id:'123'}});
    fetchLyricsFlowCommunityLyrics = async()=>{fixture.order.push('community');return fixture.community;};
    resolveUnisonLyrics = async()=>{fixture.order.push('unison');return fixture.unison;};
    resolveLyricsFlowCatalogLyrics = async()=>{fixture.order.push('flow-catalog');return null;};
    resolvePaxsenixLyrics = resolveBetterLyrics = resolveBetterLyricsQq = resolveLiriqoLyrics = resolveAmllLyrics = async()=>null;
    resolveLrcLibLyrics = async()=>fixture.fallback;
  `,context,{filename:'spicy-provider.js'});
  return {get:()=>module.exports.getLyricsForTrack(track),calls,order,writes};
}

test('provider runs right after failed LyricsFlow Community, before Unison and catalog fallbacks',async()=>{
  const h=harness();const result=await h.get();
  assert.deepEqual(h.order,['community','/v1/tracks/search',`/v1/lyrics/${id}`]);
  assert.equal(result.source,'spicylyrics');assert.equal(result.format,'spicy');
  assert.deepEqual(JSON.parse(result.text),body);
  const query=h.calls[0].url.searchParams;
  assert.equal(query.get('title'),track.title);assert.equal(query.get('artist'),track.artist);
  assert.equal(query.get('album'),track.album);assert.equal(query.get('duration'),'200');
  assert.equal(h.calls[0].options.headers.Authorization,undefined,'Proxy credentials must remain on the backend');
});
test('community hit avoids calling Spicy Lyrics',async()=>{
  const h=harness({community:{text:'[00:01]Earlier',format:'lrc',source:'community'}});
  assert.equal((await h.get()).source,'community');assert.equal(h.calls.length,0);
});
test('Spicy failure falls through to Unison',async()=>{
  const h=harness({search:[],unison:{text:'[00:01]Earlier',format:'lrc',source:'unison'}});
  assert.equal((await h.get()).source,'unison');
  assert.deepEqual(h.order,['community','/v1/tracks/search','unison']);
});
test('unsynced earlier providers do not block a synced Spicy result',async()=>{
  const h=harness({community:{text:'Plain',format:'lrc',source:'community',timed:false},unison:{text:'Plain',format:'lrc',source:'unison',timed:false}});
  assert.equal((await h.get()).source,'spicylyrics');
});
for(const invalid of [
  {...candidate,tier:'likely'}, {...candidate,tier:'version'}, {...candidate,tier:'other_artist'},
  {...candidate,title:'Example (Instrumental)'}, {...candidate,artists:['Wrong Artist']},
  {...candidate,duration:220}, {...candidate,id:'../unsafe'}, {...candidate,duration:'200'}
])test(`rejects unsafe or mismatched candidate ${JSON.stringify(invalid)}`,async()=>{
  const h=harness({search:[invalid]});assert.equal((await h.get()).source,'lrclib');assert.equal(h.calls.length,1);
});
test('a missing primary release can fall through to an equivalent variant',async()=>{
  const h=harness({search:[{...candidate,variants:[{id:otherId,duration:200}]}],lyrics:{...body,id:otherId},
    route:url=>url.pathname===`/v1/lyrics/${id}`?new Response('',{status:404}):null});
  assert.equal((await h.get()).source,'spicylyrics');assert.equal(h.calls.length,3);
});
for(const status of [401,403,429,503])test(`${status} from the proxy falls through to other providers`,async()=>{
  const h=harness({route:()=>new Response('',{status})});
  assert.equal((await h.get()).source,'lrclib');assert.equal(h.calls.length,1);
});
test('malformed, empty and mismatched payloads fall through without blocking lyrics',async()=>{
  for(const lyrics of [null,{Type:'Syllable',Content:[]},{...body,id:otherId},{...body,source:'unknown'},
    {...body,Content:[{Type:'Vocal',Lead:{Syllables:[{Text:'Broken'}]}}]}]){
    assert.equal((await harness({lyrics}).get()).source,'lrclib');
  }
  assert.equal((await harness({route:()=>new Response('invalid json')}).get()).source,'lrclib');
  assert.equal((await harness({route:()=>{throw new Error('timeout');}}).get()).source,'lrclib');
});
test('static lyrics do not override synchronized fallback providers',async()=>{
  const staticBody={...body,Type:'Static',Content:undefined,Lines:[{Text:'A plain line'}]};
  assert.equal((await harness({lyrics:staticBody}).get()).source,'lrclib');
  assert.equal((await harness({lyrics:staticBody,fallback:null}).get()).source,'spicylyrics');
});
test('cache preserves the native lyrics and attribution and invalidates the previous cache version',async()=>{
  const old={version:15,key:['Example','Artist','Album',200].join('\u001f'),savedAt:Date.now(),value:{text:'[00:01]Old',source:'lrclib'}};
  const h=harness({persisted:old});const first=await h.get();const count=h.calls.length;
  assert.equal(h.writes[0].version,16);
  assert.deepEqual(JSON.parse(h.writes[0].value.text).UploadAttribution,body.UploadAttribution);
  assert.equal((await h.get()).text,first.text);assert.equal(h.calls.length,count);
});
test('native parser preserves syllable windows, word joins, both backing phrases and alignment',async()=>{
  const {parseLyrics}=await parse;const lines=parseLyrics(JSON.stringify(body));
  assert.equal(lines.length,1);const line=lines[0];
  assert.equal(line.text,'Hello there');
  assert.deepEqual(line.words,[{text:'Hel',time:1.125,end:1.5},{text:'lo ',time:1.5,end:2},{text:'there',time:2.75,end:4.75}]);
  assert.equal(line.time,.75);assert.equal(line.end,5.5);assert.equal(line.leadEnd,4.75);
  assert.equal(line.backgroundText,'Oh Ah');assert.equal(line.backgroundWords.length,2);
  assert.equal(line.backgroundBefore,true);assert.equal(line.oppositeAligned,true);
});
test('community credits link the maker, uploader and actual provider',async()=>{
  const {parseLyrics}=await parse;const {credits}=parseLyrics(JSON.stringify(body));
  assert.deepEqual(credits.writers,['Writer']);assert.deepEqual(credits.syncers,['Sync Maker']);
  assert.equal(credits.syncerUrl,body.UploadAttribution.Maker.url);
  assert.deepEqual(credits.uploaders,['Uploader']);assert.equal(credits.uploaderUrl,body.UploadAttribution.Uploader.url);
  assert.deepEqual(credits.providers,['Spicy Lyrics']);
});
for(const source of ['apple_music','spotify']){
  test(`${source} responses are rejected because Spicy only accepts community lyrics`,async()=>{
    const {parseLyrics}=await parse;const b={...body,source};
    assert.equal(parseLyrics(JSON.stringify(b)).length,0);
    assert.equal((await harness({lyrics:b}).get()).source,'lrclib');
  });
}
test('line and static formats do not invent word timing',async()=>{
  const {parseLyrics}=await parse;
  const line=parseLyrics(JSON.stringify({...body,Type:'Line',Content:[{Type:'Vocal',Text:'Hello there',StartTime:2.5,EndTime:5}]}))[0];
  assert.equal(line.time,2.5);assert.equal(line.end,5);assert.equal(line.words,undefined);
  const plain=parseLyrics(JSON.stringify({...body,Type:'Static',Lines:[{Text:'Plain line'}]}))[0];
  assert.equal(plain.time,0);assert.equal(plain.end,undefined);assert.equal(plain.words,undefined);
});
test('invalid syllable windows degrade to real line timing and unsafe credit links are dropped',async()=>{
  const {parseLyrics}=await parse;const b=clone(body);b.Content[0].Lead.Syllables[0].EndTime=0;
  b.UploadAttribution.Maker.url='javascript:alert(1)';
  const lines=parseLyrics(JSON.stringify(b));assert.equal(lines[0].words,undefined);assert.equal(lines[0].text,'Hello there');
  assert.equal(lines.credits.syncerUrl,'');assert.deepEqual(lines.credits.syncers,['Sync Maker']);
  assert.deepEqual(parseLyrics('{invalid'),[]);
});


test('lyrics menu identifies the Spicy source and links the supplied Discord community', () => {
  const renderer = fs.readFileSync(path.join(root, 'src/renderer/renderer.js'), 'utf8');
  const label = renderer.slice(renderer.indexOf('function lyricsSourceLabel('), renderer.indexOf('function refreshLyricsSheetSource('));
  const discord = renderer.slice(renderer.indexOf('function lyricsProviderDiscord('), renderer.indexOf('function buildLyricsContent('));
  const context = vm.createContext({ localLyrics: null, syncedLyricsSource: '' });
  vm.runInContext(label + discord, context);
  context.syncedLyricsSource = vm.runInContext('lyricsSourceLabel("spicylyrics")', context);
  assert.equal(context.syncedLyricsSource, 'Spicy Lyrics');
  assert.equal(vm.runInContext('lyricsProviderDiscord().url', context), 'https://discord.gg/lyrc');
  context.localLyrics = {};
  assert.equal(vm.runInContext('lyricsProviderDiscord()', context), null);
});


test('all automatic providers supply a linked Lyrics from credit without replacing syncers', async () => {
  const {parseLyrics} = await parse;
  const renderer = fs.readFileSync(path.join(root, 'src/renderer/renderer.js'), 'utf8');
  const helpers = renderer.slice(renderer.indexOf('function lyricsSourceLabel('), renderer.indexOf('function refreshLyricsSheetSource('));
  const context = vm.createContext({});
  vm.runInContext(helpers, context);
  const cases = [
    ['unison', 'Unison (Better Lyrics)', 'https://unison.betterlyrics.org/'],
    ['betterlyrics', 'Unison (Better Lyrics)', 'https://unison.betterlyrics.org/'],
    ['lyricsflow', 'LyricsFlow', 'https://trylyricsflow.com/'],
    ['lyricsflow-community', 'LyricsFlow Community', 'https://trylyricsflow.com/'],
    ['betterlyrics-qq', 'Better Lyrics QQ', 'https://betterlyrics.org/'],
    ['paxsenix', 'Paxsenix', 'https://lyrics.paxsenix.org/'],
    ['lrclib', 'LRCLib', 'https://lrclib.net/'],
    ['amll-ttml-db', 'AMLL TTML DB', 'https://github.com/amll-dev/amll-ttml-db'],
    ['LiriQo · NetEase Cloud Music', 'LiriQo · NetEase Cloud Music', 'https://api.liriqo-alfarrizi.my.id/'],
    ['LiriQo · Unison', 'Unison (Better Lyrics)', 'https://unison.betterlyrics.org/']
  ];
  for (const [source, label, url] of cases) {
    const provider = vm.runInContext(`lyricsProviderCredit(${JSON.stringify(source)})`, context);
    const lines = parseLyrics('[00:01]Hello', '', 'Sync Maker', 'https://example.com/maker', provider);
    assert.deepEqual(lines.credits.providers, [label]);
    assert.equal(lines.credits.providerUrl, url);
    assert.deepEqual(lines.credits.syncers, ['Sync Maker']);
    assert.equal(lines.credits.syncerUrl, 'https://example.com/maker');
  }
  assert.equal(vm.runInContext('lyricsProviderCredit("")', context), null);
  assert.equal(parseLyrics('[00:01]Local file', 'local.lrc').credits, undefined);
});

test('generic attribution preserves native Spicy credits and sanitizes provider links', async () => {
  const {parseLyrics} = await parse;
  const lines = parseLyrics(JSON.stringify(body), '', '', '', {name:'Generic API',url:'https://example.com'});
  assert.deepEqual(lines.credits.providers, ['Spicy Lyrics']);
  assert.deepEqual(lines.credits.syncers, ['Sync Maker']);
  assert.deepEqual(lines.credits.uploaders, ['Uploader']);
  const unsafe = parseLyrics('[00:01]Hello', '', '', '', {name:'Provider',url:'javascript:alert(1)'});
  assert.deepEqual(unsafe.credits.providers, ['Provider']);
  assert.equal(unsafe.credits.providerUrl, '');
});

test('lyrics sheet receives the source and both contributors without flattening their roles', () => {
  const renderer = fs.readFileSync(path.join(root, 'src/renderer/renderer.js'), 'utf8');
  const build = renderer.slice(renderer.indexOf('function buildLyricsContent('), renderer.indexOf('const sheetBaseOptions ='));
  const context = vm.createContext({
    localLyrics: null, syncedLyricsSource: 'Spicy Lyrics',
    syncedLyricsSyncer: 'Maker', syncedLyricsSyncerUrl: 'https://spicylyrics.org/uid/123',
    syncedLyricsUploader: 'Uploader', syncedLyricsUploaderUrl: 'https://spicylyrics.org/uid/456',
    lyricsProviderDiscord: () => ({name:'Spicy Lyrics',url:'https://discord.gg/lyrc'}),
    createLyricsSheetContent: options => options,
    openLocalLyrics() {}, sheet: {}, window: {app: {openExternal() {}}}
  });
  vm.runInContext(build, context);
  const result = vm.runInContext('buildLyricsContent(sheet)', context);
  assert.equal(result.source, 'Spicy Lyrics');
  assert.equal(result.syncer, 'Maker'); assert.equal(result.uploader, 'Uploader');
  assert.equal(result.syncerUrl, 'https://spicylyrics.org/uid/123');
  assert.equal(result.uploaderUrl, 'https://spicylyrics.org/uid/456');
  context.localLyrics = {name:'Local lyrics'};
  const local = vm.runInContext('buildLyricsContent(sheet)', context);
  assert.equal(local.local, true); assert.equal(local.source, 'Local lyrics');
});

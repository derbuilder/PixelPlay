/* ===== Panic-Ansicht: Notentabelle (Schola) ===== */
(function(){
var SUBJ=[['Mathematik',[4.5,5,4,5.5]],['Deutsch',[5,4.5,5.5,5]],['MINT',[5.5,5,5.5,0]],['Englisch',[4,4.5,5,4.5]],['Französisch',[4,3.5,4.5,4]],['Geschichte',[5,5.5,0,0]],['Geografie',[4.5,5,5,0]],['Musik',[5.5,5,0,0]],['Bildnerisches Gestalten',[5,5.5,5,0]],['Sport',[5.5,6,5.5,0]]];
var st=jget('pp-grades',null);if(!st||st.length!==SUBJ.length)st=SUBJ.map(function(s){return s[1].slice()});
function f1(v){return String(v).replace('.',',')}
function avg(a){var s=0,n=0;a.forEach(function(v){if(v>0){s+=v;n++}});return n?s/n:0}
function cls(v){return v>=5?'g':v>=4?'o':'r'}
var body=document.getElementById('scB');if(!body)return;
body.innerHTML=SUBJ.map(function(s,i){
  return '<tr><th>'+s[0]+'</th>'+st[i].map(function(v,j){return '<td class="gc" contenteditable="true" spellcheck="false" data-i="'+i+'" data-j="'+j+'">'+(v?f1(v):'')+'</td>'}).join('')+'<td class="av" id="av'+i+'"></td><td class="zn" id="zn'+i+'"></td></tr>';
}).join('');
function recalc(){
  var tot=0,n=0,low=0;
  SUBJ.forEach(function(s,i){
    var av=avg(st[i]),zn=av?Math.round(av*2)/2:0;
    document.getElementById('av'+i).textContent=av?av.toFixed(2).replace('.',','):'–';
    var z=document.getElementById('zn'+i);z.textContent=zn?f1(zn):'–';z.className='zn '+(zn?cls(zn):'');
    if(av){tot+=av;n++;if(zn<4)low++}
  });
  var ov=n?tot/n:0,ok=ov>=4&&low<=2;
  document.getElementById('scBox').innerHTML='<div><span>Gesamtdurchschnitt</span><b>'+(ov?ov.toFixed(2).replace('.',','):'–')+'</b></div><div><span>Ungenügende Fächer</span><b>'+low+'</b></div><div><span>Promotion</span><b class="'+(ok?'g':'r')+'">'+(ok?'voraussichtlich erfüllt':'gefährdet')+'</b></div>';
}
body.addEventListener('focusout',function(e){
  var c=e.target;if(!c.classList||!c.classList.contains('gc'))return;
  var i=+c.dataset.i,j=+c.dataset.j,t=c.textContent.trim().replace(',','.'),v=t===''?0:parseFloat(t);
  if(t===''||(v>=1&&v<=6&&!isNaN(v))){st[i][j]=Math.round(v*100)/100;jset('pp-grades',st)}
  c.textContent=st[i][j]?f1(st[i][j]):'';recalc();
});
body.addEventListener('keydown',function(e){if(e.key==='Enter'){e.preventDefault();e.target.blur()}});
recalc();
/* Panic-Link (Schola) einstellbar */
var PANIC_DEFAULT='https://gossau.escola.ch/escola/login';
window.panicUrl=function(){var v=String(jget('pp-panic-url',PANIC_DEFAULT)).trim();if(!v)return '';if(!/^https?:\/\//i.test(v))v='https://'+v;return v};
var inp=document.getElementById('panicUrl');
if(inp){inp.value=jget('pp-panic-url',PANIC_DEFAULT);inp.addEventListener('change',function(){jset('pp-panic-url',inp.value.trim())})}
})();

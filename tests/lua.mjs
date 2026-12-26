// A small Lua 5.1 parser for the text checks. It knows positions, so a check can
// name the line and tell a sentence on screen from a key or a message field.
function lex(s){
  const out=[];let i=0,line=1
  const push=(t,a,b,v)=>{out.push({t,a,b,v,line});for(let k=a;k<b;k++)if(s[k]=='\n')line++}
  while(i<s.length){
    const c=s[i]
    if(c=='\n'){line++;i++;continue}
    if(/\s/.test(c)){i++;continue}
    if(s.startsWith('--',i)){
      const m=/^--\[(=*)\[/.exec(s.slice(i,i+20))
      if(m){const e=s.indexOf(']'+m[1]+']',i);const b=e+2+m[1].length;push('c',i,b,'');out.pop();for(;i<b;i++);continue}
      const e=s.indexOf('\n',i);i=e<0?s.length:e;continue}
    if(c=='"'||c=="'"){let j=i+1;while(s[j]!=c){if(s[j]=='\\')j++;j++}push('s',i,j+1,s.slice(i+1,j));i=j+1;continue}
    let m=/^\[(=*)\[/.exec(s.slice(i,i+20))
    if(m){const e=s.indexOf(']'+m[1]+']',i);const b=e+2+m[1].length;push('s',i,b,s.slice(i+m[0].length,e));i=b;continue}
    m=/^[A-Za-z_]\w*/.exec(s.slice(i,i+80))
    if(m){push('n',i,i+m[0].length,m[0]);i+=m[0].length;continue}
    m=/^(0x[0-9a-fA-F]+|\d*\.?\d+(e[+-]?\d+)?)/.exec(s.slice(i,i+40))
    if(m){push('d',i,i+m[0].length,m[0]);i+=m[0].length;continue}
    m=/^(\.\.\.|\.\.|==|~=|<=|>=)/.exec(s.slice(i,i+3))
    const o=m?m[0]:c;push('o',i,i+o.length,o);i+=o.length}
  return out}
const BP={'or':1,'and':2,'<':3,'>':3,'<=':3,'>=':3,'~=':3,'==':3,'..':5,'+':6,'-':6,'*':7,'/':7,'%':7,'^':9}
const kw=new Set('and break do else elseif end false for function if in local nil not or repeat return then true until while'.split(' '))
export function parse(src){
 const t=lex(src);let i=0
 const pk=()=>t[i]?.t=='s'?'\0s':t[i]?.v, nx=()=>t[i++], is=v=>t[i]&&t[i].t!='s'&&t[i].v===v
 const eat=v=>{if(!is(v))throw new Error('line '+t[i]?.line+' want '+v+' got '+t[i]?.v);return t[i++]}
 const end=()=>t[i-1].b
 function block(...stops){const b=[],a=t[i]?.a??0;while(i<t.length&&!stops.some(is)){b.push(stat())}return {k:'Block',b,a,e:b.length?end():a}}
 function stat(){const a=t[i].a;const n=stat0();n.a=a;n.e=end();return n}
 function stat0(){
  if(is(';')){nx();return{k:'Nop'}}
  if(is('local')){nx();if(is('function')){nx();const name=nx().v;const f=body();return{k:'LocalFunction',name,c:[f]}}
   const names=[nx().v];while(is(',')){nx();names.push(nx().v)}
   let v=[];if(is('=')){nx();v=exprs()}return{k:'Local',names,c:v}}
  if(is('function')){nx();let nm=nx().v;while(is('.')||is(':')){nm+=nx().v+nx().v}const f=body();return{k:'Function',name:nm,c:[f]}}
  if(is('if')){const c=[];nx();c.push(expr());eat('then');c.push(block('elseif','else','end'));while(is('elseif')){nx();c.push(expr());eat('then');c.push(block('elseif','else','end'))}if(is('else')){nx();c.push(block('end'))}eat('end');return{k:'If',c}}
  if(is('while')){nx();const e=expr();eat('do');const b=block('end');eat('end');return{k:'While',c:[e,b]}}
  if(is('do')){nx();const b=block('end');eat('end');return{k:'Do',c:[b]}}
  if(is('for')){nx();const names=[nx().v];while(is(',')){nx();names.push(nx().v)}let c;if(is('=')){nx();c=exprs()}else{eat('in');c=exprs()}eat('do');const b=block('end');eat('end');return{k:'For',names,c:[...c,b]}}
  if(is('repeat')){nx();const b=block('until');eat('until');return{k:'Repeat',c:[b,expr()]}}
  if(is('return')){nx();let c=[];if(!['end','else','elseif','until',';'].some(is)&&i<t.length)c=exprs();return{k:'Return',c}}
  if(is('break')){nx();return{k:'Break'}}
  const e=suffixed();if(is('=')||is(',')){const l=[e];while(is(',')){nx();l.push(suffixed())}eat('=');return{k:'Assign',l,c:[...exprs()]}}
  return{k:'CallStat',c:[e]}}
 function exprs(){const l=[expr()];while(is(',')){nx();l.push(expr())}return l}
 function body(){const a=t[i].a;eat('(');const p=[];while(!is(')')){p.push(nx().v);if(is(','))nx()}eat(')');const b=block('end');eat('end');return{k:'Func',p,c:[b],a,e:end()}}
 function primary(){const x=t[i];if(is('(')){nx();const e=expr();eat(')');return{k:'Paren',c:[e],a:x.a,e:end(),line:x.line}}
  if(x.t=='n'&&!kw.has(x.v)){nx();return{k:'Name',v:x.v,a:x.a,e:x.b,line:x.line}}throw new Error('line '+x.line+' primary '+x.v)}
 function suffixed(){let e=primary();for(;;){const a=e.a,line=t[i-1].line
   if(is('.')){nx();const n=nx();e={k:'Dot',o:e,f:n.v,a,e:end(),line}}
   else if(is('[')){nx();const x=expr();eat(']');e={k:'Index',o:e,x,a,e:end(),line}}
   else if(is(':')){nx();const n=nx();e=call({k:'Method',o:e,f:n.v,a,e:end()},a,line)}
   else if(is('(')||is('{')||t[i]?.t=='s')e=call(e,a,line)
   else return e}}
 function call(fn,a,line){let args=[];if(is('(')){nx();if(!is(')'))args=exprs();eat(')')}else if(is('{'))args=[table()];else args=[simple()];return{k:'Call',fn,args,a,e:end(),line}}
 function table(){const x=eat('{');const items=[];while(!is('}')){if(is('[')&&t[i].t=='o'){nx();const key=expr();eat(']');eat('=');items.push({key,v:expr()})}
   else if(t[i].t=='n'&&!kw.has(t[i].v)&&t[i+1].v=='='&&t[i+1].t=='o'){const n=nx().v;nx();items.push({name:n,v:expr()})}else items.push({v:expr()});if(is(',')||is(';'))nx()}eat('}');return{k:'Table',items,a:x.a,e:end(),line:x.line}}
 function simple(){const x=t[i];if(x.t=='s'){nx();return{k:'Str',v:x.v,a:x.a,e:x.b,line:x.line}}if(x.t=='d'){nx();return{k:'Num',v:x.v,a:x.a,e:x.b}}
  if(is('nil')||is('true')||is('false')||is('...')){nx();return{k:'Const',v:x.v,a:x.a,e:x.b}}
  if(is('{'))return table();if(is('function')){nx();return body()}return suffixed()}
 function expr(l=0){let e;const x=t[i];if(is('not')||is('-')||is('#')){nx();const y=expr(8);e={k:'Un',op:x.v,c:[y],a:x.a,e:end(),line:x.line}}else e=simple()
  for(;;){const o=t[i];if(!o||o.t=='s')break;const p=BP[o.v];if(!p||p<=l)break;nx();const r=expr(o.v=='..'||o.v=='^'?p-1:p);e={k:'Bin',op:o.v,c:[e,r],a:e.a,e:end(),line:o.line}}return e}
 const r=block();if(i<t.length)throw new Error('trailing '+t[i].line);return r}
export function kids(n){if(!n)return[];switch(n.k){case'Block':return n.b;case'Call':return[n.fn,...n.args];case'Method':case'Dot':return[n.o];case'Index':return[n.o,n.x];case'Table':return n.items.flatMap(x=>x.key?[x.key,x.v]:[x.v]);case'Assign':return[...n.l,...n.c];default:return n.c||[]}}
export const callee=(n,src)=>n.fn.k=='Method'?':'+n.fn.f:src.slice(n.fn.a,n.fn.e).replace(/\s+/g,'')

const bytes=s=>Buffer.from(s,'utf8')
// The value of a string literal, with escapes such as \n and \226\128\147.
export function literal(raw){
  const parts=[]
  for(let i=0;i<raw.length;i++){
    if(raw[i]!=='\\'){let j=i;while(j<raw.length&&raw[j]!=='\\')j++;parts.push(bytes(raw.slice(i,j)));i=j-1;continue}
    const code=/^\d{1,3}/.exec(raw.slice(i+1,i+4))
    if(code){parts.push(Buffer.from([Number(code[0])]));i+=code[0].length;continue}
    parts.push(bytes({n:'\n',t:'\t',r:'\r','\n':'\n'}[raw[i+1]]??raw[i+1]));i++
  }
  return Buffer.concat(parts).toString('utf8')
}
const named=(n,name)=>n?.k==='Name'&&n.v===name||n?.k==='Dot'&&n.f===name&&n.o.k==='Name'&&n.o.v==='A'
// The strings an expression can turn into: both sides of "or", the right side
// of "and", every entry of a list.
export function choices(n){
  if(!n)return[]
  if(n.k==='Str')return[n]
  if(n.k==='Paren')return choices(n.c[0])
  if(n.k==='Bin'&&n.op==='or')return[...choices(n.c[0]),...choices(n.c[1])]
  if(n.k==='Bin'&&n.op==='and')return choices(n.c[1])
  if(n.k==='Table')return n.items.flatMap(x=>choices(x.v))
  return[]
}
// The literals that go through the language files: L["x"], L("x",...), L.chat("x"), N"x".
export function marked(n){
  if(n.k==='Index'&&named(n.o,'L'))return choices(n.x)
  if(n.k!=='Call')return[]
  if(named(n.fn,'L')||named(n.fn,'N')||n.fn.k==='Dot'&&n.fn.f==='chat'&&named(n.fn.o,'L'))return choices(n.args[0])
  return[]
}
export function walk(n,visit,parent){
  if(!n)return
  visit(n,parent)
  for(const k of kids(n))walk(k,visit,n)
}

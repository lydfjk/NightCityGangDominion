-- Data-only, bounded codec and independent two-slot lab checkpoint journal.
-- No Lua code execution, base game save files, or filesystem writes on require.
local S={FORMAT=1,MAX=32*1024*1024}
local function finite(n)return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function safe_id(id)return type(id)=="string" and #id<=64 and #id>0 and id:match("^[A-Za-z0-9_-]+$")~=nil end
local function checksum(str)
 local a,b=1,0;for i=1,#str do a=(a+str:byte(i))%65521;b=(b+a)%65521 end
 return string.format("%08x",b*65536+a)
end
local function encode(v,out,depth,seen)
 assert(depth<=32,"data depth")
 local t=type(v)
 if t=="boolean" then out[#out+1]=v and "B1" or "B0"
 elseif t=="string" then out[#out+1]="S"..#v..":"..v
 elseif t=="number" then assert(finite(v),"nonfinite number");local z=string.format("%.17g",v);out[#out+1]="N"..#z..":"..z
 elseif t=="table" then
  assert(not seen[v],"cycle");seen[v]=true
  local keys={};for k in pairs(v)do assert(type(k)=="string" or finite(k),"invalid key");keys[#keys+1]=k end
  table.sort(keys,function(a,b)if type(a)~=type(b) then return type(a)<type(b) end;return a<b end)
  out[#out+1]="T"..#keys..":"
  for _,k in ipairs(keys)do encode(k,out,depth+1,seen);encode(v[k],out,depth+1,seen)end
  seen[v]=nil
 else error("unsupported data type "..t)end
end
local function serialize(v)local out={};encode(v,out,0,{});local data=table.concat(out);assert(#data<=S.MAX,"payload too large");return data end
local function parse(data)
 local i,n,entries=1,#data,0
 local function length()
  local j=data:find(":",i,true);assert(j and j-i<=9 and j>i,"bad length")
  local raw=data:sub(i,j-1);assert(raw:match("^%d+$"),"bad length")
  i=j+1;return tonumber(raw)
 end
 local function val(depth)
  assert(depth<=32 and i<=n,"truncated/deep payload")
  entries=entries+1;assert(entries<=3000000,"entry limit")
  local typ=data:sub(i,i);i=i+1
  if typ=="B" then local x=data:sub(i,i);i=i+1;assert(x=="0" or x=="1","bad boolean");return x=="1"
  elseif typ=="T" then
   local count=length();assert(count<=math.floor((n-i+1)/4),"bad table count");local t={}
   for _=1,count do local k=val(depth+1);assert(type(k)=="string" or finite(k),"bad key");assert(t[k]==nil,"duplicate key");t[k]=val(depth+1)end
   return t
  elseif typ=="S" or typ=="N" then
   local len=length();assert(len<=n-i+1,"truncated value");local z=data:sub(i,i+len-1);i=i+len
   if typ=="S" then return z end
   assert(#z<=32 and z:match("^[%+%-%.%deE]+$"),"bad numeric text");local x=tonumber(z);assert(finite(x),"bad number");return x
  else error("unknown data tag")end
 end
 local t=val(0);assert(i==n+1,"trailing data");return t
end
-- raw helper retained for migration fixtures; runtime save validates via core first.
function S.pack_data(state,campaign,generation)
 assert(safe_id(campaign) and finite(generation) and generation>=1 and generation%1==0 and generation<2147483647,"invalid checkpoint identity")
 local payload=serialize({format=S.FORMAT,campaign=campaign,generation=generation,state=state})
 return "NGD-LAB1\n"..checksum(payload).."\n"..payload
end
function S.encode(core,state,campaign,generation)
 local ok,data=pcall(function()return S.pack_data(core.snapshot(state),campaign,generation)end)
 if not ok then return nil,data end;return data
end
function S.decode(core,data,expected)
 if type(data)~="string" or #data>S.MAX+32 then return nil,"invalid checkpoint size" end
 local ok,state,meta=pcall(function()
  assert(safe_id(expected),"invalid campaign")
  local sig,sum,payload=data:match("^(NGD%-LAB1)\n([0-9a-f]+)\n(.*)$")
  assert(sig and #sum==8 and checksum(payload)==sum,"checkpoint checksum/header mismatch")
  local t=parse(payload)
  assert(t.format==S.FORMAT and t.campaign==expected and finite(t.generation) and t.generation>=1 and t.generation%1==0 and t.generation<2147483647,"format/campaign/generation mismatch")
  local from=t.state.version;assert(finite(from) and from%1==0 and from>=3 and from<=core.VERSION,"unsupported state version")
  return core.restore(t.state),{campaign=t.campaign,generation=t.generation,migrated=from~=core.VERSION,from_version=from}
 end)
 if not ok then return nil,state end;return state,meta
end
local function path(root,id,slot)return root.."/ngd_lab_"..id.."."..slot..".dat"end
local function read(core,root,id,slot)
 local name=path(root,id,slot);local f=io.open(name,"rb")
 if not f then return nil,"absent"end
 local data=f:read(S.MAX+33);local extra=f:read(1);f:close()
 if not data or extra then return nil,"oversized or empty" end
 return S.decode(core,data,id)
end
local function candidates(core,root,id)
 local best,meta,slot,issues
 issues={}
 for _,v in ipairs({"a","b"})do local s,m=read(core,root,id,v)
  if s then if not meta or m.generation>meta.generation then best,meta,slot=s,m,v end
  elseif m~="absent" then issues[#issues+1]={slot=v,error=m}end
 end
 if meta then meta.slot=slot;meta.issues=issues;meta.fallback=#issues>0 end
 return best,meta,slot,issues
end
function S.load(core,root,id)
 if type(root)~="string" or root=="" or not safe_id(id) then return nil,"invalid checkpoint directory/identity" end
 local state,meta,_,issues=candidates(core,root,id)
 if not state then return nil,"no valid checkpoint",issues end
 return state,meta
end
function S.save(core,root,id,state)
 if type(root)~="string" or root=="" or not safe_id(id) then return nil,"invalid checkpoint directory/identity" end
 local _,meta,slot,issues=candidates(core,root,id)
 -- Never overwrite both corrupt checkpoints with a new generation silently.
 if not meta and #issues>0 then return nil,"existing checkpoints invalid; choose new campaign ID or recover manually" end
 local nextslot=slot=="a" and "b" or "a";local generation=meta and meta.generation+1 or 1
 local data,err=S.encode(core,state,id,generation);if not data then return nil,err end
 local dest=path(root,id,nextslot);local temp=dest..".tmp"
 local f,e=io.open(temp,"wb");if not f then return nil,e end
 local written,we=f:write(data);local closed,ce=f:close()
 if not written or not closed then os.remove(temp);return nil,we or ce or "write failed"end
 -- Validate bytes and exact generation before changing only the inactive slot.
 local vf=io.open(temp,"rb");if not vf then os.remove(temp);return nil,"temp read failed"end
 local raw=vf:read(S.MAX+33);vf:close();local restored,rm=S.decode(core,raw,id)
 if raw~=data or not restored or rm.generation~=generation then os.remove(temp);return nil,"temp verification failed"end
 -- Windows can reject replacing an existing file. Remove only the inactive slot.
 local moved,re=os.rename(temp,dest)
 if not moved then os.remove(dest);moved,re=os.rename(temp,dest) end
 if not moved then os.remove(temp);return nil,re or "rename failed"end
 local final,fm=read(core,root,id,nextslot);if not final or fm.generation~=generation then return nil,"checkpoint readback failed"end
 return {campaign=id,generation=generation,slot=nextslot,bytes=#data}
end
return S

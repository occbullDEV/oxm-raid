// WoW Forever hides names, GUIDs and chat from addons during a fight.
// A hidden value here is a proxy that raises on every operation, like the client.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync as file} from 'node:fs'
const read=f=>file(f,'utf8')
const scripts=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(s=>s.endsWith('.lua'))
for(const version of [16001,20505,20506]){
  const vm=await Lua.create()
  try{
    await vm.doString('A={} who=1 version='+version+'\n'+read('tests/wow.lua'))
    for(const f of scripts){
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    await vm.doString(`
      fire("PLAYER_LOGIN")
      fire("PLAYER_ENTERING_WORLD",true,false)
      local function members() local t={} for n,u in pairs(A.units) do t[#t+1]=n..u end table.sort(t) return table.concat(t,"|") end
      local before,me,lead,host=members(),A.me,A.leader,A.controller
      assert(before~="" and me and lead)
      local boom=function() error("touched a secret value",2) end
      local meta={__concat=boom,__eq=boom,__lt=boom,__le=boom,__index=boom,__newindex=boom,__add=boom,__call=boom,__tostring=boom,__len=boom}
      local function secret() return setmetatable({},meta) end
      local kind=type
      issecretvalue=function(v) return kind(v)=="table" and getmetatable(v)==meta end
      -- The client still calls a hidden name a string.
      function type(v) return issecretvalue(v) and "string" or kind(v) end
      local open={UnitName=UnitName,UnitGUID=UnitGUID,UnitClass=UnitClass}
      function UnitName() return secret(),secret() end
      function UnitGUID() return secret() end
      function UnitClass() return secret(),secret() end
      -- The fight: roster noise, chat, whispers, loot chat and addon messages.
      fire("ENCOUNTER_START",secret(),secret(),secret(),secret())
      for i=1,3 do fire("GROUP_ROSTER_UPDATE") end
      fire("PARTY_LOOT_METHOD_CHANGED")
      fire("UNIT_CONNECTION","raid2",true)
      for _,e in ipairs({"CHAT_MSG_WHISPER","CHAT_MSG_SYSTEM","CHAT_MSG_LOOT","CHAT_MSG_ADDON"}) do
        fire(e,secret(),secret(),secret(),secret(),secret(),secret(),secret(),secret(),secret(),secret(),secret(),secret())
      end
      fire("CHAT_MSG_ADDON",A.prefix,secret(),"RAID",secret())
      fire("CHAT_MSG_ADDON",A.prefix,"x",secret(),secret())
      A.show("Loot") A.refresh() A.show("Plan") A.show("Setup") A.show("Trades") A.show("Priorities") A.show("Settings") A.show("History")
      fire("ENCOUNTER_END",secret(),secret(),secret(),secret(),secret())
      advance(12)
      assert(members()==before and A.me==me and A.leader==lead and A.controller==host,"the raid was lost: "..members())
      assert(A.rosterLater,"no reread was planned")
      -- After the fight a player who left in the meantime is gone.
      for k,v in pairs(open) do _G[k]=v end
      table.remove(names)
      fire("PLAYER_REGEN_ENABLED")
      assert(not A.rosterLater and members()~=before,"the group was not read again")
    `)
    console.log('PASS '+version+' hidden names, GUIDs, chat and loot: no error, group kept, reread after the fight')
  }finally{vm.global.close()}
}

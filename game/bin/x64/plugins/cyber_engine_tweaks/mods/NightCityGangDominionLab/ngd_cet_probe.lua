-- Optional read-only diagnostic. No registration and not called by init.lua.
-- No guessed quest facts, checkpoint IDs, zone mappings or native clock conversions.
local C={}
function C.read(game,decode_seconds)
 local result={identity_verified=false,scene_verified=false,adapter="read-only-unverified"}
 if type(game)~="table" and type(game)~="userdata" then return result end
 local ok,player=pcall(function()return game.GetPlayer()end)
 result.player_present=ok and player~=nil
 local clock_ok,raw=pcall(function()return game.GetTimeSystem():GetGameTime()end)
 result.clock_present=clock_ok and raw~=nil
 if result.clock_present and type(decode_seconds)=="function" then
  local decoded,n=pcall(decode_seconds,raw)
  if decoded and type(n)=="number" and n==n and n>=0 and n<math.huge then result.game_seconds=n end
 end
 return result
end
return C

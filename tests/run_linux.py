from ctypes import CDLL, c_void_p, c_char_p, c_int, c_size_t, POINTER, c_longlong, CFUNCTYPE
from ctypes.util import find_library
from pathlib import Path
import os,sys
os.chdir(Path(__file__).resolve().parents[1])
lib=CDLL(find_library("lua5.4") or "liblua5.4.so.0")
lib.luaL_newstate.restype=c_void_p
lib.luaL_openlibs.argtypes=[c_void_p]
lib.luaL_loadfilex.argtypes=[c_void_p,c_char_p,c_char_p];lib.luaL_loadfilex.restype=c_int
lib.lua_pcallk.argtypes=[c_void_p,c_int,c_int,c_int,c_longlong,c_void_p];lib.lua_pcallk.restype=c_int
lib.lua_tolstring.argtypes=[c_void_p,c_int,POINTER(c_size_t)];lib.lua_tolstring.restype=c_char_p
lib.lua_close.argtypes=[c_void_p]
L=lib.luaL_newstate()
if not L: raise MemoryError("lua state")
try:
    lib.luaL_openlibs(L)
    err=lib.luaL_loadfilex(L,os.fsencode(sys.argv[1] if len(sys.argv)>1 else "tests/test.lua"),None)
    if not err: err=lib.lua_pcallk(L,0,0,0,0,None)
    if err: print(lib.lua_tolstring(L,-1,None).decode("utf-8","replace"),file=sys.stderr)
finally: lib.lua_close(L)
sys.exit(bool(err))

-- Redzure — one-liner listo para ejecutar en Madium / Blox Fruits.
-- En esta sesion game:HttpGet devuelve un Instance; request() si devuelve string.
local u = "https://raw.githubusercontent.com/loxerblox401-star/redzure/main/loader.lua?v=" .. os.time()
local r = request({ Url = u, Method = "GET" })
loadstring(r.Body)()

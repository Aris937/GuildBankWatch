-- (généré par Developpement/tools/wheel_media.py : ne pas modifier à la main)
-- les pièces de la roue du jackpot (3.2.0) : leur place dans Media/Wheel_<thème>.tga, en pixels
local ADDON, ns = ...
local A = { w = 1024, h = 512, pointer = { 120, -18 } }
A.simple = { file = "Wheel_simple", face = { 298, 2, 272, 272 }, icon_glass = { 978, 2, 12, 11 }, icon_list = { 994, 2, 12, 11 }, icon_pie = { 1010, 2, 12, 11 }, icon_replay = { 962, 2, 12, 12 }, line10 = { 938, 2, 4, 32 }, line14 = { 946, 2, 4, 32 }, line32 = { 954, 2, 4, 32 }, over = { 730, 2, 140, 140 }, pointer = { 874, 2, 60, 40 }, top = { 2, 2, 292, 292 }, under = { 574, 2, 152, 152 } }
A.dore = { file = "Wheel_dore", face = { 298, 2, 272, 272 }, icon_glass = { 978, 2, 12, 11 }, icon_list = { 994, 2, 12, 11 }, icon_pie = { 1010, 2, 12, 11 }, icon_replay = { 962, 2, 12, 12 }, line10 = { 938, 2, 4, 32 }, line14 = { 946, 2, 4, 32 }, line32 = { 954, 2, 4, 32 }, over = { 730, 2, 140, 140 }, pointer = { 874, 2, 60, 40 }, top = { 2, 2, 292, 292 }, under = { 574, 2, 152, 152 } }
ns.WheelAtlas = A

-- Error Text.
local m = GB.modules.ExtrasErrorText
check(m and m.category == "interface" and m.enabled and m.title, "error text: registered, on its page, on and titled")

check(UIErrorsFrame._font[2] == 22 and UIErrorsFrame._font[3] == "OUTLINE" and UIErrorsFrame._w == 800, "error text: bigger and wider")
disable(GB.modules.ExtrasErrorText)
check(UIErrorsFrame._font[2] == 16 and UIErrorsFrame._w == 512 and UIErrorsFrame._h == 60, "error text: restored when off")

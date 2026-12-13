#Requires AutoHotkey v2.0
#SingleInstance Force

; ============================================================================
; Portable USB Gemini Helper (AutoHotkey v2)
; 1) Выделяешь текст -> жмёшь Alt+Q -> ответ ИИ в буфере обмена
; 2) Делаешь скриншот области (Win+Shift+S) -> ответ ИИ сам в буфере обмена
; ============================================================================

global ConfigPath := A_ScriptDir "\config.ini"
global ApiKey := ""
global Model := "gemini-3.5-flash-lite"
global SystemPrompt := "Выводи ТОЛЬКО конечный ответ. Без пояснений, без рассуждений, без вводных слов, без форматирования и без Markdown. Если это тест — выведи только правильный вариант. Если задача — только итоговое число или результат."
global HotkeyStr := "!q"
global AutoScreenshot := 1
global ShowStatus := 1
global TimeoutMs := 30000
global IsBusy := false

Init()

Init() {
    global ConfigPath, ApiKey, Model, SystemPrompt, HotkeyStr, AutoScreenshot, ShowStatus, TimeoutMs

    EnsureConfigExists()
    cfg := LoadConfig(ConfigPath)

    ApiKey := Trim(cfg.Get("api_key", ""))
    Model := Trim(cfg.Get("model", "gemini-3.5-flash-lite"))
    SystemPrompt := cfg.Get("system_prompt", SystemPrompt)
    HotkeyStr := Trim(cfg.Get("hotkey", "!q"))
    AutoScreenshot := Integer(cfg.Get("auto_screenshot", "1"))
    ShowStatus := Integer(cfg.Get("show_status", "1"))
    TimeoutMs := Integer(cfg.Get("timeout_ms", "30000"))

    ; Настраиваем меню в трее
    A_IconTip := "Gemini Helper (" HotkeyStr ")"
    A_TrayMenu.Delete()
    A_TrayMenu.Add("Открыть config.ini", (*) => Run('notepad.exe "' ConfigPath '"'))
    A_TrayMenu.Add("Перезагрузить", (*) => Reload())
    A_TrayMenu.Add()
    A_TrayMenu.Add("Выход", (*) => ExitApp())

    try {
        Hotkey(HotkeyStr, OnTrigger)
    } catch as err {
        MsgBox("Неверная горячая клавиша в config.ini: " HotkeyStr "`n" err.Message, "Gemini Helper", "Icon!")
        ExitApp()
    }

    if (AutoScreenshot = 1) {
        OnClipboardChange(OnClipChange)
    }

    if (ApiKey = "" || ApiKey = "ВСТАВЬ_СЮДА_СВОЙ_API_КЛЮЧ") {
        ShowToast("⚠ Укажи API-ключ в config.ini", 3000)
    } else {
        ShowToast("Gemini Helper запущен (" HotkeyStr " / Win+Shift+S)", 1800)
    }
}

LoadConfig(path) {
    cfg := Map()
    content := FileRead(path, "UTF-8")
    for rawLine in StrSplit(content, "`n", "`r") {
        line := Trim(rawLine)
        if (line = "" || SubStr(line, 1, 1) = ";" || SubStr(line, 1, 1) = "[" || SubStr(line, 1, 1) = "#")
            continue
        eqPos := InStr(line, "=")
        if (eqPos > 1) {
            k := Trim(SubStr(line, 1, eqPos - 1))
            v := Trim(SubStr(line, eqPos + 1))
            cfg[k] := v
        }
    }
    return cfg
}

EnsureConfigExists() {
    global ConfigPath
    if !FileExist(ConfigPath) {
        defaultIni := "[Gemini]`r`n"
            . "api_key=ВСТАВЬ_СЮДА_СВОЙ_API_КЛЮЧ`r`n"
            . "model=gemini-3.5-flash-lite`r`n"
            . "system_prompt=Выводи ТОЛЬКО конечный ответ. Без пояснений, без рассуждений, без вводных слов, без форматирования и без Markdown. Если это тест — выведи только правильный вариант. Если задача — только итоговое число или результат.`r`n"
            . "`r`n"
            . "[Settings]`r`n"
            . "hotkey=!q`r`n"
            . "auto_screenshot=1`r`n"
            . "show_status=1`r`n"
            . "timeout_ms=30000`r`n"
        FileAppend(defaultIni, ConfigPath, "UTF-8")
    }
}

; ============================================================================
; Авто-обработка скриншота из буфера обмена (Win+Shift+S и др.)
; ============================================================================

OnClipChange(DataType) {
    global IsBusy, ApiKey
    ; DataType = 2 означает нетекстовые данные (например, картинка)
    if (DataType != 2 || IsBusy)
        return
    if (ApiKey = "" || ApiKey = "ВСТАВЬ_СЮДА_СВОЙ_API_КЛЮЧ")
        return
    ; Проверяем, есть ли именно изображение (CF_BITMAP = 2)
    if !DllCall("IsClipboardFormatAvailable", "UInt", 2)
        return

    ; Запускаем обработку с небольшой задержкой, чтобы инструмент скриншота освободил буфер
    SetTimer(ProcessClipboardImage, -250)
}

ProcessClipboardImage() {
    global IsBusy
    if IsBusy
        return
    IsBusy := true
    try {
        b64Png := ClipboardImageToBase64Png()
        if (b64Png = "")
            return

        ShowToast("⏳ Анализирую скриншот...", 0)
        answer := AskGeminiImage(b64Png)
        A_Clipboard := answer
        ShowToast("✅ Ответ по скриншоту в буфере", 1800)
    } catch as err {
        ShowToast("❌ Ошибка: " err.Message, 3500)
    } finally {
        IsBusy := false
    }
}

; ============================================================================
; Обработка выделенного текста по горячей клавише (Alt+Q)
; ============================================================================

OnTrigger(*) {
    global ApiKey, IsBusy

    if IsBusy {
        ShowToast("⏳ Предыдущий запрос ещё выполняется...", 1200)
        return
    }

    if (ApiKey = "" || ApiKey = "ВСТАВЬ_СЮДА_СВОЙ_API_КЛЮЧ") {
        ShowToast("❌ Не указан api_key в config.ini", 2500)
        return
    }

    IsBusy := true
    try {
        ; 1. Ждём отпускания Alt/Ctrl/Shift и копируем выделенный текст
        KeyWait("Alt", "T0.5")
        KeyWait("Ctrl", "T0.5")
        KeyWait("Shift", "T0.5")
        savedClip := ClipboardAll()
        A_Clipboard := ""
        Send("^c")

        if !ClipWait(1) {
            A_Clipboard := savedClip
            ; Если текст не выделен, но в буфере лежит картинка — решим её
            if DllCall("IsClipboardFormatAvailable", "UInt", 2) {
                b64Png := ClipboardImageToBase64Png()
                if (b64Png != "") {
                    ShowToast("⏳ Анализирую скриншот...", 0)
                    answer := AskGeminiImage(b64Png)
                    A_Clipboard := answer
                    ShowToast("✅ Ответ по скриншоту в буфере", 1800)
                    return
                }
            }
            ShowToast("⚠ Текст не выделен", 1200)
            return
        }

        selectedText := Trim(A_Clipboard, " `t`r`n")
        if (selectedText = "") {
            A_Clipboard := savedClip
            ShowToast("⚠ Выделен пустой текст", 1200)
            return
        }

        ShowToast("⏳ Думаю...", 0)

        ; 2. Отправляем запрос в Gemini API
        answer := AskGeminiText(selectedText)

        ; 3. Кладём ответ в буфер обмена
        A_Clipboard := answer
        ShowToast("✅ Ответ в буфере обмена", 1500)
    } catch as err {
        ShowToast("❌ Ошибка: " err.Message, 3500)
    } finally {
        IsBusy := false
    }
}

; ============================================================================
; Запросы к Gemini API (текст и изображение)
; ============================================================================

AskGeminiText(userText) {
    global SystemPrompt
    body := '{"system_instruction":{"parts":[{"text":"' JsonEscape(SystemPrompt) '"}]},'
          . '"contents":[{"role":"user","parts":[{"text":"' JsonEscape(userText) '"}]}]}'
    return SendGeminiRequest(body)
}

AskGeminiImage(b64Png) {
    global SystemPrompt
    prompt := "Реши задачу или ответь на вопрос с этого скриншота."
    body := '{"system_instruction":{"parts":[{"text":"' JsonEscape(SystemPrompt) '"}]},'
          . '"contents":[{"role":"user","parts":['
          . '{"text":"' JsonEscape(prompt) '"},'
          . '{"inline_data":{"mime_type":"image/png","data":"' b64Png '"}}'
          . ']}]}'
    return SendGeminiRequest(body)
}

SendGeminiRequest(body) {
    global ApiKey, Model, TimeoutMs

    url := "https://generativelanguage.googleapis.com/v1beta/models/" Model ":generateContent"

    whr := ComObject("WinHttp.WinHttpRequest.5.1")
    whr.SetTimeouts(10000, 10000, 15000, TimeoutMs)
    whr.Open("POST", url, false)
    whr.SetRequestHeader("Content-Type", "application/json; charset=utf-8")
    whr.SetRequestHeader("x-goog-api-key", ApiKey)
    whr.Send(StrToUtf8Bytes(body))

    status := whr.Status
    respText := Utf8BytesToStr(whr.ResponseBody)

    parsed := JsonParse(respText)

    if (status != 200) {
        errMsg := "HTTP " status
        if (parsed is Map && parsed.Has("error") && parsed["error"] is Map && parsed["error"].Has("message")) {
            errMsg := parsed["error"]["message"]
        }
        throw Error(errMsg)
    }

    if (parsed is Map && parsed.Has("candidates") && parsed["candidates"] is Array && parsed["candidates"].Length >= 1) {
        cand := parsed["candidates"][1]
        if (cand is Map && cand.Has("content") && cand["content"] is Map && cand["content"].Has("parts")) {
            parts := cand["content"]["parts"]
            if (parts is Array && parts.Length >= 1) {
                result := ""
                for part in parts {
                    if (part is Map && part.Has("text")) {
                        result .= part["text"]
                    }
                }
                result := Trim(result, " `t`r`n")
                if (result != "")
                    return result
            }
        }
    }

    throw Error("Пустой ответ от модели")
}

; ============================================================================
; Конвертация изображения из буфера обмена (CF_BITMAP) в Base64 PNG через GDI+
; ============================================================================

ClipboardImageToBase64Png() {
    hGdiplus := DllCall("LoadLibrary", "Str", "gdiplus.dll", "Ptr")
    if !hGdiplus
        return ""

    si := Buffer(24, 0)
    NumPut("UInt", 1, si, 0)
    pToken := 0
    if (DllCall("gdiplus\GdiplusStartup", "Ptr*", &pToken, "Ptr", si, "Ptr", 0) != 0) {
        DllCall("FreeLibrary", "Ptr", hGdiplus)
        return ""
    }

    b64 := ""
    pBitmap := 0
    pStream := 0

    try {
        ; Открываем буфер обмена с несколькими попытками (если его ещё держит Snipping Tool)
        opened := false
        loop 5 {
            if DllCall("OpenClipboard", "Ptr", 0) {
                opened := true
                break
            }
            Sleep(50)
        }
        if !opened
            return ""

        hBitmap := DllCall("GetClipboardData", "UInt", 2, "Ptr") ; CF_BITMAP = 2
        if hBitmap {
            DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "Ptr", hBitmap, "Ptr", 0, "Ptr*", &pBitmap)
        }
        DllCall("CloseClipboard")

        if !pBitmap
            return ""

        clsid := Buffer(16, 0)
        DllCall("ole32\CLSIDFromString", "WStr", "{557CF406-1A04-11D3-9A73-0000F81EF32E}", "Ptr", clsid)

        if (DllCall("ole32\CreateStreamOnHGlobal", "Ptr", 0, "Int", true, "Ptr*", &pStream) != 0)
            return ""

        if (DllCall("gdiplus\GdipSaveImageToStream", "Ptr", pBitmap, "Ptr", pStream, "Ptr", clsid, "Ptr", 0) != 0)
            return ""

        hMem := 0
        DllCall("ole32\GetHGlobalFromStream", "Ptr", pStream, "Ptr*", &hMem)
        size := DllCall("GlobalSize", "Ptr", hMem, "UPtr")
        if (size > 0) {
            pData := DllCall("GlobalLock", "Ptr", hMem, "Ptr")
            if pData {
                b64Len := 0
                DllCall("crypt32\CryptBinaryToStringW", "Ptr", pData, "UInt", size, "UInt", 0x40000001, "Ptr", 0, "UInt*", &b64Len)
                if (b64Len > 0) {
                    b64Buf := Buffer(b64Len * 2, 0)
                    DllCall("crypt32\CryptBinaryToStringW", "Ptr", pData, "UInt", size, "UInt", 0x40000001, "Ptr", b64Buf, "UInt*", &b64Len)
                    b64 := StrGet(b64Buf, b64Len, "UTF-16")
                }
                DllCall("GlobalUnlock", "Ptr", hMem)
            }
        }
    } finally {
        if pStream
            ObjRelease(pStream)
        if pBitmap
            DllCall("gdiplus\GdipDisposeImage", "Ptr", pBitmap)
        DllCall("gdiplus\GdiplusShutdown", "Ptr", pToken)
        DllCall("FreeLibrary", "Ptr", hGdiplus)
    }

    return b64
}

; ============================================================================
; Утилиты: уведомления, UTF-8 и минимальный JSON-парсер
; ============================================================================

ShowToast(msg, durationMs := 1500) {
    global ShowStatus
    if !ShowStatus
        return
    ToolTip(msg)
    if (durationMs > 0) {
        SetTimer(() => ToolTip(), -durationMs)
    }
}

StrToUtf8Bytes(str) {
    stream := ComObject("ADODB.Stream")
    stream.Type := 2 ; adTypeText
    stream.Charset := "utf-8"
    stream.Open()
    stream.WriteText(str)
    stream.Position := 0
    stream.Type := 1 ; adTypeBinary
    stream.Position := 3 ; пропускаем UTF-8 BOM (EF BB BF)
    bytes := stream.Read()
    stream.Close()
    return bytes
}

Utf8BytesToStr(bytes) {
    stream := ComObject("ADODB.Stream")
    stream.Type := 1 ; adTypeBinary
    stream.Open()
    stream.Write(bytes)
    stream.Position := 0
    stream.Type := 2 ; adTypeText
    stream.Charset := "utf-8"
    text := stream.ReadText()
    stream.Close()
    return text
}

JsonEscape(str) {
    str := StrReplace(str, "\", "\\")
    str := StrReplace(str, '"', '\"')
    str := StrReplace(str, "`r", "\r")
    str := StrReplace(str, "`n", "\n")
    str := StrReplace(str, "`t", "\t")
    str := StrReplace(str, "`b", "\b")
    str := StrReplace(str, "`f", "\f")
    str := RegExReplace(str, "[\x00-\x08\x0B\x0C\x0E-\x1F]", " ")
    return str
}

JsonParse(jsonStr) {
    pos := 1
    len := StrLen(jsonStr)
    return ParseValue()

    SkipWs() {
        while (pos <= len) {
            ch := SubStr(jsonStr, pos, 1)
            if (ch = " " || ch = "`t" || ch = "`r" || ch = "`n")
                pos++
            else
                break
        }
    }

    ParseValue() {
        SkipWs()
        if (pos > len)
            throw Error("Неожиданный конец JSON")
        ch := SubStr(jsonStr, pos, 1)
        if (ch = "{")
            return ParseObject()
        if (ch = "[")
            return ParseArray()
        if (ch = '"')
            return ParseString()
        if (ch = "t" && SubStr(jsonStr, pos, 4) = "true") {
            pos += 4
            return true
        }
        if (ch = "f" && SubStr(jsonStr, pos, 5) = "false") {
            pos += 5
            return false
        }
        if (ch = "n" && SubStr(jsonStr, pos, 4) = "null") {
            pos += 4
            return ""
        }
        return ParseNumber()
    }

    ParseObject() {
        obj := Map()
        pos++ ; пропускаем '{'
        SkipWs()
        if (SubStr(jsonStr, pos, 1) = "}") {
            pos++
            return obj
        }
        loop {
            SkipWs()
            key := ParseString()
            SkipWs()
            if (SubStr(jsonStr, pos, 1) != ":")
                throw Error("Ожидалось ':' в JSON")
            pos++
            val := ParseValue()
            obj[key] := val
            SkipWs()
            ch := SubStr(jsonStr, pos, 1)
            if (ch = "}") {
                pos++
                return obj
            }
            if (ch != ",")
                throw Error("Ожидалось ',' или '}' в JSON")
            pos++
        }
    }

    ParseArray() {
        arr := []
        pos++ ; пропускаем '['
        SkipWs()
        if (SubStr(jsonStr, pos, 1) = "]") {
            pos++
            return arr
        }
        loop {
            arr.Push(ParseValue())
            SkipWs()
            ch := SubStr(jsonStr, pos, 1)
            if (ch = "]") {
                pos++
                return arr
            }
            if (ch != ",")
                throw Error("Ожидалось ',' или ']' в JSON")
            pos++
        }
    }

    ParseString() {
        pos++ ; пропускаем '"'
        out := ""
        while (pos <= len) {
            ch := SubStr(jsonStr, pos, 1)
            pos++
            if (ch = '"')
                return out
            if (ch = "\") {
                esc := SubStr(jsonStr, pos, 1)
                pos++
                switch esc {
                    case '"': out .= '"'
                    case "\": out .= "\"
                    case "/": out .= "/"
                    case "b": out .= "`b"
                    case "f": out .= "`f"
                    case "n": out .= "`n"
                    case "r": out .= "`r"
                    case "t": out .= "`t"
                    case "u":
                        hex := SubStr(jsonStr, pos, 4)
                        pos += 4
                        out .= Chr(Integer("0x" hex))
                    default:
                        out .= esc
                }
            } else {
                out .= ch
            }
        }
        throw Error("Незакрытая строка в JSON")
    }

    ParseNumber() {
        start := pos
        while (pos <= len) {
            ch := SubStr(jsonStr, pos, 1)
            if InStr("0123456789+-eE.", ch)
                pos++
            else
                break
        }
        numStr := SubStr(jsonStr, start, pos - start)
        return Number(numStr)
    }
}

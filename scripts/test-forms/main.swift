// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only
//
// Checks what the forms let a language model write:
//   swiftc -o test-forms ai/Sources/ACEStep/Forms.swift scripts/test-forms/main.swift

import Foundation

let forms = Forms([
    #"{"do":"<=louder|quieter>","<=tracks|all_except>":<+Bas|Bas 2|Gitar (sağ)|Şarkı>,"db":<number>}"#,
    #"{"do":"rename","track":"<=Bas|Bas 2>","name":<text>}"#,
    #"{"do":"<=loud|none>"}"#,
])

/// nil if it cannot be written, else whether it is complete.
func written(_ text: String) -> Bool? { forms.after(Array(text.utf8), from: forms.start).map(forms.isComplete) }

func expect(_ result: Bool?, _ texts: String...) {
    for text in texts where written(text) != result {
        print("FAIL: \(text) is \(String(describing: written(text)))")
        exit(1)
    }
}

let long = String(repeating: "a", count: 200)
expect(true, #"[{"do":"louder","tracks":["Bas"],"db":3}]"#, #"[{"do":"quieter","all_except":["Bas 2","Gitar (sağ)","Şarkı"],"db":-12.25},{"do":"none"}]"#,
       #"[{"do":"rename","track":"Bas","name":"Gitar (sağ) 🎸"}]"#, #"[{"do":"rename","track":"Bas","name":""}]"#, #"[{"do":"loud"}]"#, "[{\"do\":\"rename\",\"track\":\"Bas\",\"name\":\"\(long)\"}]")
expect(false, "", "[", #"[{"do":"lou"#, #"[{"do":"louder","tracks":["Bas"#, #"[{"do":"none"},"#, #"[{"do":"rename","track":"Bas","name":"a"#)
expect(nil, "{", "[]", " [", #"[{"do":"mute"}]"#, #"[{"do":"louder","tracks":[],"db":3}]"#, #"[{"do":"louder","tracks":["Bas 3"],"db":3}]"#, #"[{"do":"louder","tracks":["Bas"],"db":1 + 2}]"#,
       #"[{"do":"louder","tracks":["Bas"],"db":.5}]"#, #"[{"do":"louder","tracks":["Bas"],"db":1.}]"#, #"[{"do":"rename","track":"Bas","name":"a\"b"}]"#, "[{\"do\":\"rename\",\"track\":\"Bas\",\"name\":\"\n",
       "[{\"do\":\"rename\",\"track\":\"Bas\",\"name\":\"\(long)a", #"[{"do":"none"}]]"#, #"[{"do":"none"},]"#)
// A letter in two pieces.
let letter = Array("ş".utf8)
let first = forms.after(Array(#"[{"do":"rename","track":"Bas","name":""#.utf8) + [letter[0]], from: forms.start)!
guard forms.after([letter[1]] + Array("\"}]".utf8), from: first).map(forms.isComplete) == true else { print("FAIL: a letter in two pieces"); exit(1) }
print("PASS")

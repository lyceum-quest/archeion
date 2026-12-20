# Letters of a Greek token, from its UTF-8: whether a word is printed in plain capitals (a heading, Westcott-Hort's
# opening words, a dialogue's speaker label) or carries a capital or digit inside it (a source artefact). Used by
# check-tokens.roc and fix-tokens.roc.
Greek :: [].{

	Letter : [Upper, Lower, Digit, Other]

	# Code points, from UTF-8 (2- and 3-byte sequences are all Greek needs; longer ones are skipped).
	points : List(U8) -> List(U32)
	points = |bytes| {
		var $out = []
		var $i = 0
		n = List.len(bytes)
		while $i < n {
			b0 = U8.to_u32(List.get(bytes, $i) ?? 0)
			b1 = U8.to_u32(List.get(bytes, $i + 1) ?? 128)
			b2 = U8.to_u32(List.get(bytes, $i + 2) ?? 128)
			if b0 < 128 {
				$out = List.append($out, b0)
				$i = $i + 1
			} else if b0 >= 224 and b0 < 240 {
				$out = List.append($out, (b0 - 224) * 4096 + (b1 - 128) * 64 + (b2 - 128))
				$i = $i + 3
			} else if b0 >= 192 and b0 < 224 {
				$out = List.append($out, (b0 - 192) * 64 + (b1 - 128))
				$i = $i + 2
			} else {
				$i = $i + 1
			}
		}
		$out
	}

	letter : U32 -> Letter
	letter = |c| {
		low = c % 16
		if c >= 48 and c <= 57 {
			Digit
		} else if c == 178 or c == 179 or c == 185 or (c >= 0x2070 and c <= 0x2079) {
			Digit
		} else if c >= 0x391 and c <= 0x3A9 {
			Upper
		} else if c == 0x390 or (c >= 0x3AC and c <= 0x3CE) {
			Lower
		} else if (c >= 0x1F00 and c <= 0x1F6F) or (c >= 0x1F80 and c <= 0x1FAF) {
			if low >= 8 Upper else Lower
		} else if c >= 0x1F70 and c <= 0x1F7D {
			Lower
		} else if c >= 0x1FB0 and c <= 0x1FFC {
			if low >= 8 and low <= 12 Upper else if low <= 7 and c != 0x1FC0 and c != 0x1FC1 and c != 0x1FD5 Lower else Other
		} else {
			Other
		}
	}

	# Every letter a plain capital (no breathing or accent), as an edition prints a heading.
	capitals : Str -> Bool
	capitals = |form| {
		cs = points(Str.to_utf8(form))
		letters = List.keep_if(cs, |c| letter(c) == Upper or letter(c) == Lower)
		!List.is_empty(letters) and List.all(letters, |c| c >= 0x391 and c <= 0x3A9)
	}

	# A lemma of two or more Greek letters with no accent or breathing (αρχη), or ending in a medial σ (ιησουσ). The
	# enclitics, which have no accent of their own, are not bare.
	bare : Str -> Bool
	bare = |lemma| if List.contains(enclitics, lemma) Bool.False else {
		cs = List.keep_if(points(Str.to_utf8(lemma)), |c| letter(c) == Upper or letter(c) == Lower)
		plain = List.all(cs, |c| (c >= 0x391 and c <= 0x3A9) or (c >= 0x3B1 and c <= 0x3C9))
		(List.len(cs) >= 2 and plain) or List.last(cs) == Ok(0x3C3)
	}

	enclitics = ["τις", "τε", "γε", "μιν", "νιν", "πως", "πω", "πη", "πῃ", "τοι", "ποι", "ποθι", "ποτε", "ποθεν", "που", "περ", "νυν", "νυ", "κε", "κεν", "θην", "ρα", "σφι", "σφιν", "σφισι"]

	# Whether a word starts with a vowel with smooth breathing (ἀ, ἐ, ᾐ, Ἀ…), as the second word of a crasis does; in a
	# diphthong (αὐ, εἰ) the breathing is on its second vowel.
	smooth : Str -> Bool
	smooth = |form| match points(Str.to_utf8(form)) {
		[c, d, ..] if c == 0x3B1 or c == 0x3B5 or c == 0x3BF or c == 0x391 or c == 0x395 or c == 0x39F => breathed(d)
		[c, ..] => breathed(c)
		[] => Bool.False
	}

	# Whether a word starts with a vowel (with or without breathing and accents), as the second word of a crasis does.
	vowel_start : Str -> Bool
	vowel_start = |form| match points(Str.to_utf8(form)) {
		[c, ..] => List.contains([0x3B1, 0x3B5, 0x3B7, 0x3B9, 0x3BF, 0x3C5, 0x3C9, 0x391, 0x395, 0x397, 0x399, 0x39F, 0x3A5, 0x3A9], c) or (c >= 0x3AC and c <= 0x3AF) or (c >= 0x3CC and c <= 0x3CE) or (c >= 0x1F00 and c <= 0x1FFC and c != 0x1FE4 and c != 0x1FE5 and c != 0x1FEC)
		[] => Bool.False
	}

	breathed = |c| ((c >= 0x1F00 and c <= 0x1F6F) or (c >= 0x1F80 and c <= 0x1FAF)) and c % 2 == 0

	# A token of one consonant and nothing else (no elision mark): never a word.
	stray : Str -> Bool
	stray = |form| match points(Str.to_utf8(form)) {
		[c] => letter(c) != Other and letter(c) != Digit and !List.contains([0x391, 0x395, 0x397, 0x399, 0x39F, 0x3A5, 0x3A9, 0x3B1, 0x3B5, 0x3B7, 0x3B9, 0x3BF, 0x3C5, 0x3C9], c) and (c < 0x1F00)
		_ => Bool.False
	}

	# A capital after a small letter, or a digit beside Greek letters.
	mixed : Str -> Bool
	mixed = |form| {
		kinds = List.map(points(Str.to_utf8(form)), letter)
		greek = List.any(kinds, |k| k == Upper or k == Lower)
		var $lower = Bool.False
		var $found = Bool.False
		for k in kinds {
			if k == Lower {
				$lower = Bool.True
			} else if k == Upper and $lower {
				$found = Bool.True
			}
		}
		$found or (greek and List.contains(kinds, Digit))
	}
}

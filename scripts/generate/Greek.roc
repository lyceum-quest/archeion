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

	# ---------- lemma and form ----------

	# Whether a lemma fits its form at all: OGA's lemmatiser sometimes chose a related word (πεπληροφορημένων as
	# βεβαίως, Ἰσαάκ as ἀβραάμ, τήρησον as φυλάσσω). Accents and breathings are dropped and ττ read as σσ; the
	# lemma loses its ending (-ω, -ομαι, -μι, a contract vowel, -ος, -η…). The form fits when it shares three letters in
	# a row with that stem, or when it has the stem's first consonant followed by another of its consonants, aspirates
	# and the voiced stops counting as their plain velar or dental (φ π, χ γ κ, θ δ τ, ζ σ; labials stay apart so that
	# β is not π), with doubled consonants (reduplication), a nasal infix (λαμβάνω, ἱκνέομαι), -σκ- (εὑρίσκω) and the τ
	# of -πτω set aside. Suppletive verbs and pronouns (εἶπον for λέγω, ἡμεῖς for ἐγώ), compounds of the irregular verbs,
	# and the forms in `allowed` fit by definition.
	lemma_fits : Str, Str -> Bool
	lemma_fits = |form, lemma| {
		f = norm(form)
		l = norm(lemma)
		if List.len(l) <= 3 or List.len(f) < 2 {
			Bool.True
		} else if List.any(suppletive, |s| norm(s) == l) or List.any(compoundable, |s| List.len(norm(s)) >= 4 and ends_with(l, norm(s))) {
			Bool.True
		} else if List.any(allowed, |(al, af)| norm(al) == l and contains(f, norm(af))) {
			Bool.True
		} else {
			c = core(l)
			List.len(c) < 2 or fits(f, c)
		}
	}

	suppletive = ["λέγω", "εἶπον", "ἔρχομαι", "ὁράω", "εἶδον", "οἶδα", "φέρω", "ἐσθίω", "τρέχω", "αἱρέω", "εἰμί", "εἶμι", "ἐγώ", "σύ", "ὁ", "ἡμεῖς", "ὑμεῖς", "μέγας", "ἀγαθός", "κακός", "πολύς", "φημί", "ὅς", "οὗτος", "αὐτός", "ἐκεῖνος", "εἷς", "μικρός", "ὀλίγος", "καλός", "ῥᾴδιος", "πωλέω", "ὠνέομαι", "θνῄσκω", "κτείνω", "πάσχω", "ἔχω", "γυνή", "ζάω", "ὅστις", "τις", "τίς", "ἑαυτοῦ", "σφεῖς", "δύο", "πᾶς", "ὅδε", "κύων", "ὕδωρ", "ἐλαύνω", "ὄλλυμι", "πίπτω", "τίκτω", "ζεύς", "ἥσσων", "κρείσσων", "ταχύς", "λαμβάνω", "πίνω", "βαίνω", "πρός", "τάσσω", "ἥδομαι", "ἧμαι", "ῥώννυμι", "σῴζω", "σώζω", "ἵημι", "τίθημι", "δίδωμι", "ἵστημι", "γίγνομαι", "γιγνώσκω", "πυνθάνομαι", "μανθάνω", "τυγχάνω", "λανθάνω", "ἀνοίγνυμι", "ἀνοίγω", "εὑρίσκω", "ἁλίσκομαι", "ἐγείρω", "πείθω", "τρέφω", "στέλλω", "φθείρω", "σπείρω", "ἀγείρω", "μένω", "νέμω", "κάμνω", "τέμνω", "ἄγω", "πλέω", "δέω", "χέω", "ῥέω", "καίω", "κλαίω", "ἀμφότερος", "ὠθέω", "βλώσκω", "θείνω", "καίνυμαι", "κεῖμαι", "ἀείδω"]

	# Irregular verbs whose compounds keep the irregularity (ἀπῆλθεν, ἀπέρχομαι); the short ones (ἔχω, ἄγω) are matched
	# whole only, or every word ending in -έχω would pass.
	compoundable = ["ἔρχομαι", "φέρω", "αἱρέω", "ὁράω", "ἐσθίω", "τρέχω", "λέγω", "εἶμι", "ἔχω", "βαίνω", "πίπτω", "τίθημι", "ἵημι", "ἵστημι", "δίδωμι", "λαμβάνω", "πίνω", "θνῄσκω", "κτείνω", "ἄγω", "μανθάνω", "πάσχω", "τυγχάνω", "τάσσω", "στέλλω", "φθείρω", "σπείρω", "ἐγείρω", "ἐλαύνω", "ὄλλυμι", "σῴζω", "σώζω", "ἅπτω", "κλαίω", "καίω"]

	# Forms that fit their lemma though the stems differ: a lemma and a part of the form (reviewed 2026-12-20).
	allowed = [("ἐμπνέω", "πνε"), ("κάθημαι", "ημ"), ("ἐμβάπτω", "βαψ"), ("ἔρδω", "ερξ"), ("ἐθίζω", "ειθ"), ("εἴδομαι", "εεισ"), ("ἕννυμι", "εσσ"), ("ἁνδάνω", "αδ"), ("ὀσμή", "οδμ"), ("αἰνίσσομαι", "ηνικ"), ("ὅστε", "τε"), ("νίζω", "νιπ"), ("ἅπτω", "ημμ"), ("ἐνάπτω", "ημμ"), ("ἐμπίμπλημι", "πλ"), ("ἐμπίμπρημι", "πρ"), ("τέσσαρες", "πισυρ"), ("πατέομαι", "πασ"), ("κατά", "κα"), ("ἀείδω", "ᾳσ")]

	# A word's letters as plain small letters (no accents or breathings, σ for ς), other characters dropped, ττ as σσ.
	norm : Str -> List(U32)
	norm = |word| {
		var $out = []
		for c in points(Str.to_utf8(word)) {
			b = base(c)
			if b != 0 {
				$out = List.append($out, b)
			}
		}
		replace_tt($out)
	}

	replace_tt : List(U32) -> List(U32)
	replace_tt = |letters| {
		var $out = []
		var $i = 0
		n = List.len(letters)
		while $i < n {
			c = List.get(letters, $i) ?? 0
			if c == 0x3C4 and List.get(letters, $i + 1) == Ok(0x3C4) {
				$out = List.concat($out, [0x3C3, 0x3C3])
				$i = $i + 2
			} else {
				$out = List.append($out, c)
				$i = $i + 1
			}
		}
		$out
	}

	# The plain small letter of a Greek letter, or 0.
	base : U32 -> U32
	base = |c| {
		alpha = 0x3B1
		epsilon = 0x3B5
		eta = 0x3B7
		iota = 0x3B9
		omicron = 0x3BF
		upsilon = 0x3C5
		omega = 0x3C9
		low = c % 16
		if c == 0x3C2 {
			0x3C3
		} else if c >= 0x3B1 and c <= 0x3C9 {
			c
		} else if c >= 0x391 and c <= 0x3A9 and c != 0x3A2 {
			c + 0x20
		} else if c == 0x3AC or c == 0x386 {
			alpha
		} else if c == 0x3AD or c == 0x388 {
			epsilon
		} else if c == 0x3AE or c == 0x389 {
			eta
		} else if c == 0x3AF or c == 0x38A or c == 0x3CA or c == 0x390 {
			iota
		} else if c == 0x3CC or c == 0x38C {
			omicron
		} else if c == 0x3CD or c == 0x38E or c == 0x3CB or c == 0x3B0 {
			upsilon
		} else if c == 0x3CE or c == 0x38F {
			omega
		} else if c >= 0x1F00 and c <= 0x1F0F {
			alpha
		} else if c >= 0x1F10 and c <= 0x1F1F {
			epsilon
		} else if c >= 0x1F20 and c <= 0x1F2F {
			eta
		} else if c >= 0x1F30 and c <= 0x1F3F {
			iota
		} else if c >= 0x1F40 and c <= 0x1F4F {
			omicron
		} else if c >= 0x1F50 and c <= 0x1F5F {
			upsilon
		} else if c >= 0x1F60 and c <= 0x1F6F {
			omega
		} else if c >= 0x1F70 and c <= 0x1F7D {
			List.get([alpha, alpha, epsilon, epsilon, eta, eta, iota, iota, omicron, omicron, upsilon, upsilon, omega, omega], U32.to_u64(low)) ?? 0
		} else if c >= 0x1F80 and c <= 0x1F8F {
			alpha
		} else if c >= 0x1F90 and c <= 0x1F9F {
			eta
		} else if c >= 0x1FA0 and c <= 0x1FAF {
			omega
		} else if c >= 0x1FB0 and c <= 0x1FBC and c != 0x1FB5 {
			alpha
		} else if c >= 0x1FC2 and c <= 0x1FCC and c != 0x1FC5 {
			eta
		} else if c >= 0x1FD0 and c <= 0x1FDB {
			iota
		} else if c == 0x1FE4 or c == 0x1FE5 or c == 0x1FEC {
			0x3C1
		} else if c >= 0x1FE0 and c <= 0x1FEB {
			upsilon
		} else if c >= 0x1FF2 and c <= 0x1FFC and c != 0x1FF5 {
			omega
		} else {
			0
		}
	}

	endings = ["ομαι", "αμαι", "ημαι", "υμαι", "ουμαι", "ωμαι", "νυμι", "ημι", "ωμι", "υμι", "μι", "ευς", "ης", "ας", "ις", "υς", "ος", "ον", "ων", "ηρ", "ωρ", "ω", "η", "α", "ι", "υ", "ο", "ε"]

	# A lemma's stem: its first matching ending dropped (leaving at least two letters), then a contract vowel.
	core : List(U32) -> List(U32)
	core = |l| {
		var $c = l
		var $done = Bool.False
		for e in endings {
			ne = norm(e)
			if !$done and ends_with($c, ne) and List.len($c) >= List.len(ne) + 2 {
				$c = List.take_first($c, List.len($c) - List.len(ne))
				$done = Bool.True
			}
		}
		last = List.last($c) ?? 0
		if (last == 0x3B5 or last == 0x3B1 or last == 0x3BF) and List.len($c) >= 3 List.drop_last($c, 1) else $c
	}

	# The consonants of a stem, with φ π, χ γ ξ κ, θ δ τ, ζ σ merged and doubled ones once.
	skeleton : List(U32) -> List(U32)
	skeleton = |letters| {
		var $out = []
		for ch in letters {
			mapped = if ch == 0x3C6 [0x3C0] else if ch == 0x3C7 or ch == 0x3B3 [0x3BA] else if ch == 0x3BE [0x3BA, 0x3C3] else if ch == 0x3C8 [0x3C0, 0x3C3] else if ch == 0x3B8 or ch == 0x3B4 [0x3C4] else if ch == 0x3B6 [0x3C3] else if List.contains([0x3B1, 0x3B5, 0x3B7, 0x3B9, 0x3BF, 0x3C5, 0x3C9], ch) [] else [ch]
			for m in mapped {
				if List.last($out) != Ok(m) {
					$out = List.append($out, m)
				}
			}
		}
		$out
	}

	fits : List(U32), List(U32) -> Bool
	fits = |f, c| {
		if run(f, c) >= (if List.len(c) < 3 List.len(c) else 3) {
			Bool.True
		} else {
			fs = skeleton(f)
			k = skeleton(c)
			n = List.len(k)
			nasal = if n > 1 and List.last(k) == Ok(0x3BD) [List.drop_last(k, 1)] else []
			inchoative = if n > 2 and ends_with(k, [0x3C3, 0x3BA]) [List.drop_last(k, 2)] else []
			labial = if n > 1 and ends_with(k, [0x3C0, 0x3C4]) [List.drop_last(k, 1)] else []
			List.any(List.concat(List.concat(List.concat([k], nasal), inchoative), labial), |ks| order(fs, ks))
		}
	}

	# The stem's first consonant in the form, then another of its consonants after it (or the form has only that one).
	order : List(U32), List(U32) -> Bool
	order = |fs, ks| match ks {
		[] => Bool.True
		[first, .. as rest] => {
			match index_of(fs, first) {
				Ok(i) => List.is_empty(rest) or List.len(fs) == 1 or List.any(rest, |x| List.contains(List.drop_first(fs, i + 1), x))
				Err(_) => Bool.False
			}
		}
	}

	index_of : List(U32), U32 -> Try(U64, [NotFound])
	index_of = |list, x| {
		var $i = 0
		for y in list {
			if y == x {
				return Ok($i)
			}
			$i = $i + 1
		}
		Err(NotFound)
	}

	# The longest run of letters two words share.
	run : List(U32), List(U32) -> U64
	run = |a, b| {
		var $best = 0
		var $i = 0
		while $i < List.len(a) {
			var $j = 0
			while $j < List.len(b) {
				var $k = 0
				while ($i + $k) < List.len(a) and ($j + $k) < List.len(b) and List.get(a, $i + $k) == List.get(b, $j + $k) {
					$k = $k + 1
				}
				if $k > $best {
					$best = $k
				}
				$j = $j + 1
			}
			$i = $i + 1
		}
		$best
	}

	ends_with : List(U32), List(U32) -> Bool
	ends_with = |a, b| List.len(a) >= List.len(b) and List.drop_first(a, List.len(a) - List.len(b)) == b

	contains : List(U32), List(U32) -> Bool
	contains = |a, b| {
		var $i = 0
		var $found = List.is_empty(b)
		while !$found and ($i + List.len(b)) <= List.len(a) {
			if List.sublist(a, { start: $i, len: List.len(b) }) == b {
				$found = Bool.True
			}
			$i = $i + 1
		}
		$found
	}
}

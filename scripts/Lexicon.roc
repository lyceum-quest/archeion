# The pure half of scripts/lexica.roc: Perseus LSJ entries (TEI, Beta Code keys) reduced to the rows of lsj.db, and Opera
# Graeca Adnotata tags spelled out as morph.db's columns.
Lexicon :: [].{

	# ---------- Greek text ----------

	# Code points, from UTF-8.
	points : List(U8) -> List(U32)
	points = |bytes| {
		var $out = []
		var $i = 0
		n = List.len(bytes)
		while $i < n {
			b0 = U8.to_u32(List.get(bytes, $i) ?? 0)
			b1 = U8.to_u32(List.get(bytes, $i + 1) ?? 128)
			b2 = U8.to_u32(List.get(bytes, $i + 2) ?? 128)
			b3 = U8.to_u32(List.get(bytes, $i + 3) ?? 128)
			if b0 < 128 {
				$out = List.append($out, b0)
				$i = $i + 1
			} else if b0 >= 240 {
				$out = List.append($out, (b0 - 240) * 262144 + (b1 - 128) * 4096 + (b2 - 128) * 64 + (b3 - 128))
				$i = $i + 4
			} else if b0 >= 224 {
				$out = List.append($out, (b0 - 224) * 4096 + (b1 - 128) * 64 + (b2 - 128))
				$i = $i + 3
			} else if b0 >= 192 {
				$out = List.append($out, (b0 - 192) * 64 + (b1 - 128))
				$i = $i + 2
			} else {
				$i = $i + 1
			}
		}
		$out
	}

	text : List(U32) -> Str
	text = |cs| {
		var $bytes = []
		for c in cs {
			$bytes = List.concat($bytes, utf8(c))
		}
		Str.from_utf8_lossy($bytes)
	}

	utf8 : U32 -> List(U8)
	utf8 = |c|
		if c < 0x80 {
			[U32.to_u8_wrap(c)]
		} else if c < 0x800 {
			[U32.to_u8_wrap(0xC0 + c // 64), U32.to_u8_wrap(0x80 + c % 64)]
		} else if c < 0x10000 {
			[U32.to_u8_wrap(0xE0 + c // 4096), U32.to_u8_wrap(0x80 + (c // 64) % 64), U32.to_u8_wrap(0x80 + c % 64)]
		} else {
			[U32.to_u8_wrap(0xF0 + c // 262144), U32.to_u8_wrap(0x80 + (c // 4096) % 64), U32.to_u8_wrap(0x80 + (c // 64) % 64), U32.to_u8_wrap(0x80 + c % 64)]
		}

	# The lookup key the Lyceum website computes (normalizeGreek in its internal/db/morph.go, which lsj.go's lookups
	# call): accents, breathings, iota subscripts and diaereses dropped, capitals lowered, final ς as σ. Oxia forms count
	# as their tonos equivalents, as NFC makes them.
	normalize : Str -> Str
	normalize = |s| text(List.map(points(Str.to_utf8(s)), |c| {
		t = tonos(c)
		b = base_letter(t)
		if b == 0 lower(t) else b
	}))

	# The website's table (its replacer's pairs, in its order): the base letter a form stands for, or 0.
	base_letter : U32 -> U32
	base_letter = |c| match c {
		0x3AC => 0x3B1
		0x1F70 => 0x3B1
		0x1FB6 => 0x3B1
		0x1F00 => 0x3B1
		0x1F01 => 0x3B1
		0x1F04 => 0x3B1
		0x1F05 => 0x3B1
		0x1F02 => 0x3B1
		0x1F03 => 0x3B1
		0x1F06 => 0x3B1
		0x1F07 => 0x3B1
		0x1FB3 => 0x3B1
		0x1FB4 => 0x3B1
		0x1FB2 => 0x3B1
		0x1FB7 => 0x3B1
		0x1F80 => 0x3B1
		0x1F81 => 0x3B1
		0x1F84 => 0x3B1
		0x1F85 => 0x3B1
		0x1F82 => 0x3B1
		0x1F83 => 0x3B1
		0x1F86 => 0x3B1
		0x1F87 => 0x3B1
		0x1F08 => 0x3B1
		0x1F09 => 0x3B1
		0x1F0C => 0x3B1
		0x1F0D => 0x3B1
		0x1F0A => 0x3B1
		0x1F0B => 0x3B1
		0x1F0E => 0x3B1
		0x1F0F => 0x3B1
		0x391 => 0x3B1
		0x386 => 0x3B1
		0x3AD => 0x3B5
		0x1F72 => 0x3B5
		0x1F10 => 0x3B5
		0x1F11 => 0x3B5
		0x1F14 => 0x3B5
		0x1F15 => 0x3B5
		0x1F12 => 0x3B5
		0x1F13 => 0x3B5
		0x1F18 => 0x3B5
		0x1F19 => 0x3B5
		0x1F1C => 0x3B5
		0x1F1D => 0x3B5
		0x1F1A => 0x3B5
		0x1F1B => 0x3B5
		0x395 => 0x3B5
		0x388 => 0x3B5
		0x3AE => 0x3B7
		0x1F74 => 0x3B7
		0x1FC6 => 0x3B7
		0x1F20 => 0x3B7
		0x1F21 => 0x3B7
		0x1F24 => 0x3B7
		0x1F25 => 0x3B7
		0x1F22 => 0x3B7
		0x1F23 => 0x3B7
		0x1F26 => 0x3B7
		0x1F27 => 0x3B7
		0x1FC3 => 0x3B7
		0x1FC4 => 0x3B7
		0x1FC2 => 0x3B7
		0x1FC7 => 0x3B7
		0x1F90 => 0x3B7
		0x1F91 => 0x3B7
		0x1F94 => 0x3B7
		0x1F95 => 0x3B7
		0x1F92 => 0x3B7
		0x1F93 => 0x3B7
		0x1F96 => 0x3B7
		0x1F97 => 0x3B7
		0x1F28 => 0x3B7
		0x1F29 => 0x3B7
		0x1F2C => 0x3B7
		0x1F2D => 0x3B7
		0x1F2A => 0x3B7
		0x1F2B => 0x3B7
		0x1F2E => 0x3B7
		0x1F2F => 0x3B7
		0x397 => 0x3B7
		0x389 => 0x3B7
		0x3AF => 0x3B9
		0x1F76 => 0x3B9
		0x1FD6 => 0x3B9
		0x1F30 => 0x3B9
		0x1F31 => 0x3B9
		0x1F34 => 0x3B9
		0x1F35 => 0x3B9
		0x1F32 => 0x3B9
		0x1F33 => 0x3B9
		0x1F36 => 0x3B9
		0x1F37 => 0x3B9
		0x3CA => 0x3B9
		0x390 => 0x3B9
		0x1FD2 => 0x3B9
		0x1FD7 => 0x3B9
		0x1FD1 => 0x3B9
		0x1FD0 => 0x3B9
		0x1F38 => 0x3B9
		0x1F39 => 0x3B9
		0x1F3C => 0x3B9
		0x1F3D => 0x3B9
		0x1F3A => 0x3B9
		0x1F3B => 0x3B9
		0x1F3E => 0x3B9
		0x1F3F => 0x3B9
		0x399 => 0x3B9
		0x38A => 0x3B9
		0x3CC => 0x3BF
		0x1F78 => 0x3BF
		0x1F40 => 0x3BF
		0x1F41 => 0x3BF
		0x1F44 => 0x3BF
		0x1F45 => 0x3BF
		0x1F42 => 0x3BF
		0x1F43 => 0x3BF
		0x1F48 => 0x3BF
		0x1F49 => 0x3BF
		0x1F4C => 0x3BF
		0x1F4D => 0x3BF
		0x1F4A => 0x3BF
		0x1F4B => 0x3BF
		0x39F => 0x3BF
		0x38C => 0x3BF
		0x3CD => 0x3C5
		0x1F7A => 0x3C5
		0x1FE6 => 0x3C5
		0x1F50 => 0x3C5
		0x1F51 => 0x3C5
		0x1F54 => 0x3C5
		0x1F55 => 0x3C5
		0x1F52 => 0x3C5
		0x1F53 => 0x3C5
		0x1F56 => 0x3C5
		0x1F57 => 0x3C5
		0x3CB => 0x3C5
		0x3B0 => 0x3C5
		0x1FE2 => 0x3C5
		0x1FE7 => 0x3C5
		0x1FE1 => 0x3C5
		0x1FE0 => 0x3C5
		0x1F59 => 0x3C5
		0x1F5D => 0x3C5
		0x1F5B => 0x3C5
		0x1F5F => 0x3C5
		0x3A5 => 0x3C5
		0x38E => 0x3C5
		0x3CE => 0x3C9
		0x1F7C => 0x3C9
		0x1FF6 => 0x3C9
		0x1F60 => 0x3C9
		0x1F61 => 0x3C9
		0x1F64 => 0x3C9
		0x1F65 => 0x3C9
		0x1F62 => 0x3C9
		0x1F63 => 0x3C9
		0x1F66 => 0x3C9
		0x1F67 => 0x3C9
		0x1FF3 => 0x3C9
		0x1FF4 => 0x3C9
		0x1FF2 => 0x3C9
		0x1FF7 => 0x3C9
		0x1FA0 => 0x3C9
		0x1FA1 => 0x3C9
		0x1FA4 => 0x3C9
		0x1FA5 => 0x3C9
		0x1FA2 => 0x3C9
		0x1FA3 => 0x3C9
		0x1FA6 => 0x3C9
		0x1FA7 => 0x3C9
		0x1F68 => 0x3C9
		0x1F69 => 0x3C9
		0x1F6C => 0x3C9
		0x1F6D => 0x3C9
		0x1F6A => 0x3C9
		0x1F6B => 0x3C9
		0x1F6E => 0x3C9
		0x1F6F => 0x3C9
		0x3A9 => 0x3C9
		0x38F => 0x3C9
		0x1FE5 => 0x3C1
		0x1FE4 => 0x3C1
		0x1FEC => 0x3C1
		0x3A1 => 0x3C1
		0x3C2 => 0x3C3
		0x3A3 => 0x3C3
		0x392 => 0x3B2
		0x393 => 0x3B3
		0x394 => 0x3B4
		0x396 => 0x3B6
		0x398 => 0x3B8
		0x39A => 0x3BA
		0x39B => 0x3BB
		0x39C => 0x3BC
		0x39D => 0x3BD
		0x39E => 0x3BE
		0x3A0 => 0x3C0
		0x3A4 => 0x3C4
		0x3A6 => 0x3C6
		0x3A7 => 0x3C7
		0x3A8 => 0x3C8
		_ => 0
	}

	# NFC's canonical singletons: an oxia vowel is its tonos equivalent.
	tonos : U32 -> U32
	tonos = |c| match c {
		0x1F71 => 0x3AC
		0x1F73 => 0x3AD
		0x1F75 => 0x3AE
		0x1F77 => 0x3AF
		0x1F79 => 0x3CC
		0x1F7B => 0x3CD
		0x1F7D => 0x3CE
		0x1FD3 => 0x390
		0x1FE3 => 0x3B0
		0x1FBB => 0x386
		0x1FC9 => 0x388
		0x1FCB => 0x389
		0x1FDB => 0x38A
		0x1FF9 => 0x38C
		0x1FEB => 0x38E
		0x1FFB => 0x38F
		_ => c
	}

	# What strings.ToLower does to the capitals the table leaves.
	lower : U32 -> U32
	lower = |c|
		if c >= 0x41 and c <= 0x5A {
			c + 32
		} else if c == 0x3DC {
			0x3DD
		} else if ((c >= 0x1F00 and c <= 0x1F6F) or (c >= 0x1F80 and c <= 0x1FAF)) and c % 16 >= 8 {
			c - 8
		} else {
			match c {
				0x1FB8 => 0x1FB0
				0x1FB9 => 0x1FB1
				0x1FBA => 0x1F70
				0x1FBC => 0x1FB3
				0x1FC8 => 0x1F72
				0x1FCA => 0x1F74
				0x1FCC => 0x1FC3
				0x1FD8 => 0x1FD0
				0x1FD9 => 0x1FD1
				0x1FDA => 0x1F76
				0x1FE8 => 0x1FE0
				0x1FE9 => 0x1FE1
				0x1FEA => 0x1F7A
				0x1FEC => 0x1FE5
				0x1FF8 => 0x1F78
				0x1FFA => 0x1F7C
				0x1FFC => 0x1FF3
				_ => c
			}
		}

	# A form that can be a Greek word: it has a Greek letter, and is not one consonant with no elision mark (δ, τ, κ:
	# an elision or crasis that lost its mark, or a numeral; check-tokens calls them stray letters).
	greek_word : Str -> Bool
	greek_word = |form| {
		cs = points(Str.to_utf8(normalize(form)))
		letters = List.keep_if(cs, |c| c >= 0x3B1 and c <= 0x3C9)
		vowel = |c| List.contains([0x3B1, 0x3B5, 0x3B7, 0x3B9, 0x3BF, 0x3C5, 0x3C9], c)
		!List.is_empty(letters) and !(List.len(cs) == 1 and !List.any(letters, vowel))
	}

	# ---------- Beta Code ----------

	# Perseus Beta Code as precomposed (NFC) Greek: `*` before a capital and its marks, ) ( breathings, / \ = accents,
	# | iota subscript, + diaeresis, ' an apostrophe. Vowel lengths (^ _), a homograph's number, and editorial brackets
	# are dropped; a σ that ends a word is ς.
	beta : Str -> Str
	beta = |code| {
		cs = Str.to_utf8(Str.replace_each(Str.replace_each(Str.replace_each(code, "&lt;", ""), "&gt;", ""), "&amp;", ""))
		var $out = []
		var $capital = Bool.False
		var $marks = { breath: 0, accent: 0, iota: Bool.False, diaeresis: Bool.False }
		var $letter = 0
		for b in cs {
			mark = match b {
				')' => Breath(1)
				'(' => Breath(2)
				'/' => Accent(2)
				'\\' => Accent(1)
				'=' => Accent(3)
				'|' => Iota
				'+' => Diaeresis
				_ => NoMark
			}
			match mark {
				Breath(n) => {
					$marks = { ..$marks, breath: n }
				}
				Accent(n) => {
					$marks = { ..$marks, accent: n }
				}
				Iota => {
					$marks = { ..$marks, iota: Bool.True }
				}
				Diaeresis => {
					$marks = { ..$marks, diaeresis: Bool.True }
				}
				NoMark => {
					if b == '*' {
						$out = List.concat($out, if $letter == 0 [] else compose($letter, $marks))
						$letter = 0
						$marks = { breath: 0, accent: 0, iota: Bool.False, diaeresis: Bool.False }
						$capital = Bool.True
					} else {
						base = letter(b)
						if base != 0 {
							if $capital {
								# A capital's marks come before it: keep them for it.
								$letter = base - 32
								$capital = Bool.False
							} else {
								$out = List.concat($out, if $letter == 0 [] else compose($letter, $marks))
								$letter = base
								$marks = { breath: 0, accent: 0, iota: Bool.False, diaeresis: Bool.False }
							}
						} else if b == '\'' or b == '-' or b == ' ' {
							$out = List.concat($out, if $letter == 0 [] else compose($letter, $marks))
							$letter = 0
							$marks = { breath: 0, accent: 0, iota: Bool.False, diaeresis: Bool.False }
							$out = List.append($out, if b == '\'' 0x2019 else U8.to_u32(b))
						} else {
							{}
						}
					}
				}
			}
		}
		done = List.concat($out, if $letter == 0 [] else compose($letter, $marks))
		text(final_sigma(done))
	}

	letter : U8 -> U32
	letter = |b| match b {
		'a' => 0x3B1
		'b' => 0x3B2
		'g' => 0x3B3
		'd' => 0x3B4
		'e' => 0x3B5
		'z' => 0x3B6
		'h' => 0x3B7
		'q' => 0x3B8
		'i' => 0x3B9
		'k' => 0x3BA
		'l' => 0x3BB
		'm' => 0x3BC
		'n' => 0x3BD
		'c' => 0x3BE
		'o' => 0x3BF
		'p' => 0x3C0
		'r' => 0x3C1
		's' => 0x3C3
		't' => 0x3C4
		'u' => 0x3C5
		'f' => 0x3C6
		'x' => 0x3C7
		'y' => 0x3C8
		'w' => 0x3C9
		_ => 0
	}

	final_sigma : List(U32) -> List(U32)
	final_sigma = |cs| List.map_with_index(cs, |c, i| {
		next = List.get(cs, i + 1) ?? 0x20
		if c == 0x3C3 and (next == 0x20 or next == 0x2D or next == 0x2019) 0x3C2 else c
	})

	# A letter with its marks (breath 1 smooth, 2 rough; accent 1 grave, 2 acute, 3 circumflex) as one code point where
	# Unicode has it, or else the letter and combining marks.
	compose : U32, { breath : U32, accent : U32, iota : Bool, diaeresis : Bool } -> List(U32)
	compose = |c, m| {
		upper = c < 0x3B1
		low = if upper c + 32 else c
		accent_offset = match m.accent {
			1 => 2
			2 => 4
			3 => 6
			_ => 0
		}
		precomposed = if m.breath != 0 and !m.diaeresis {
			if low == 0x3C1 {
				if upper (if m.breath == 2 0x1FEC else 0) else if m.breath == 1 0x1FE4 else 0x1FE5
			} else {
				iota_base = match low {
					0x3B1 => 0x1F80
					0x3B7 => 0x1F90
					0x3C9 => 0x1FA0
					_ => 0
				}
				plain_base = match low {
					0x3B1 => 0x1F00
					0x3B5 => 0x1F10
					0x3B7 => 0x1F20
					0x3B9 => 0x1F30
					0x3BF => 0x1F40
					0x3C5 => 0x1F50
					0x3C9 => 0x1F60
					_ => 0
				}
				base = if m.iota iota_base else plain_base
				no_circumflex = low == 0x3B5 or low == 0x3BF
				no_smooth_capital = upper and low == 0x3C5 and m.breath == 1
				if base == 0 or (no_circumflex and m.accent == 3) or no_smooth_capital {
					0
				} else {
					base + (if upper 8 else 0) + (m.breath - 1) + accent_offset
				}
			}
		} else if m.breath == 0 and !upper {
			if m.iota {
				row = match low {
					0x3B1 => 0x1FB0
					0x3B7 => 0x1FC0
					0x3C9 => 0x1FF0
					_ => 0
				}
				if row == 0 or m.diaeresis 0 else row + (match m.accent {
					1 => 2
					2 => 4
					3 => 7
					_ => 3
				})
			} else if m.diaeresis {
				match (low, m.accent) {
					(0x3B9, 0) => 0x3CA
					(0x3C5, 0) => 0x3CB
					(0x3B9, 1) => 0x1FD2
					(0x3C5, 1) => 0x1FE2
					(0x3B9, 2) => 0x390
					(0x3C5, 2) => 0x3B0
					(0x3B9, 3) => 0x1FD7
					(0x3C5, 3) => 0x1FE7
					_ => 0
				}
			} else {
				match (low, m.accent) {
					(_, 0) => c
					(0x3B1, 1) => 0x1F70
					(0x3B5, 1) => 0x1F72
					(0x3B7, 1) => 0x1F74
					(0x3B9, 1) => 0x1F76
					(0x3BF, 1) => 0x1F78
					(0x3C5, 1) => 0x1F7A
					(0x3C9, 1) => 0x1F7C
					(0x3B1, 2) => 0x3AC
					(0x3B5, 2) => 0x3AD
					(0x3B7, 2) => 0x3AE
					(0x3B9, 2) => 0x3AF
					(0x3BF, 2) => 0x3CC
					(0x3C5, 2) => 0x3CD
					(0x3C9, 2) => 0x3CE
					(0x3B1, 3) => 0x1FB6
					(0x3B7, 3) => 0x1FC6
					(0x3B9, 3) => 0x1FD6
					(0x3C5, 3) => 0x1FE6
					(0x3C9, 3) => 0x1FF6
					_ => 0
				}
			}
		} else if m.breath == 0 and !m.iota and !m.diaeresis {
			match (low, m.accent) {
				(_, 0) => c
				(0x3B1, 2) => 0x386
				(0x3B5, 2) => 0x388
				(0x3B7, 2) => 0x389
				(0x3B9, 2) => 0x38A
				(0x3BF, 2) => 0x38C
				(0x3C5, 2) => 0x38E
				(0x3C9, 2) => 0x38F
				_ => 0
			}
		} else {
			0
		}
		if precomposed != 0 {
			[precomposed]
		} else {
			breath = match m.breath {
				1 => [0x313]
				2 => [0x314]
				_ => []
			}
			accent = match m.accent {
				1 => [0x300]
				2 => [0x301]
				3 => [0x342]
				_ => []
			}
			List.concat(List.concat(List.concat(List.concat([c], breath), if m.diaeresis [0x308] else []), accent), if m.iota [0x345] else [])
		}
	}

	# ---------- LSJ entries ----------

	Entry : { lemma : Str, senses : List(Str), heads : List(Str), picks : List(Str), short : Str, see : Str, size : U64 }

	# The entries of one of the Perseus LSJ files (grc.lsj.perseus-engN.xml): each <entryFree>'s headword (its Beta Code
	# key), every English translation (<tr>) it gives in order, its short definition, and the headword a bare
	# cross-reference points to ("v. εἴδω", "= εἷς").
	entries : Str -> List(Entry)
	entries = |xml| {
		var $out = []
		for chunk in List.drop_first(Str.split_on(xml, "<entryFree"), 1) {
			whole = match Str.split_first(chunk, "</entryFree>") {
				Ok({ before, after: _ }) => before
				Err(_) => chunk
			}
			match Str.split_first(whole, ">") {
				Ok({ before: attrs, after: raw }) => {
					key = attribute(attrs, "key")
					lemma = beta(strip_digits(key))
					if lemma != "" {
						body = drop_elements(raw, "etym")
						senses = translations(body)
						see = reference(body)
						picks = if List.is_empty(senses) [] else first_senses(body, senses)
						short = if List.is_empty(senses) gist(body) else Str.join_with(picks, "; ")
						if short != "" or see != "" {
							$out = List.append($out, { lemma, senses: List.map(senses, |s| s.text), heads: sense_heads(body, senses), picks, short, see, size: Str.count_utf8_bytes(body) })
						}
					}
				}
				Err(_) => {}
			}
		}
		$out
	}

	attribute : Str, Str -> Str
	attribute = |attrs, name| match Str.split_first(attrs, " ${name}=\"") {
		Ok({ before: _, after }) => match Str.split_first(after, "\"") {
			Ok({ before: value, after: _ }) => value
			Err(_) => ""
		}
		Err(_) => match Str.split_first(attrs, "\n${name}=\"") {
			Ok({ before: _, after }) => match Str.split_first(after, "\"") {
				Ok({ before: value, after: _ }) => value
				Err(_) => ""
			}
			Err(_) => attribute_any_space(attrs, name)
		}
	}

	attribute_any_space : Str, Str -> Str
	attribute_any_space = |attrs, name| match Str.split_first(Str.replace_each(Str.replace_each(attrs, "\t", " "), "\n", " "), " ${name}=\"") {
		Ok({ before: _, after }) => match Str.split_first(after, "\"") {
			Ok({ before: value, after: _ }) => value
			Err(_) => ""
		}
		Err(_) => ""
	}

	strip_digits : Str -> Str
	strip_digits = |key| {
		bytes = Str.to_utf8(key)
		var $end = List.len(bytes)
		while $end > 0 and (List.get(bytes, $end - 1) ?? 0) >= '0' and (List.get(bytes, $end - 1) ?? 0) <= '9' {
			$end = $end - 1
		}
		Str.from_utf8_lossy(List.take_first(bytes, $end))
	}

	# Removes every <name ...>...</name> (not nested).
	drop_elements : Str, Str -> Str
	drop_elements = |body, name| {
		parts = Str.split_on(body, "<${name}")
		var $out = List.first(parts) ?? ""
		for part in List.drop_first(parts, 1) {
			# Only the element itself (<etym ...> or <etym>), not a longer tag name.
			if Str.starts_with(part, " ") or Str.starts_with(part, ">") or Str.starts_with(part, "\n") {
				$out = Str.concat($out, match Str.split_first(part, "</${name}>") {
					Ok({ before: _, after }) => after
					Err(_) => ""
				})
			} else {
				$out = Str.concat(Str.concat($out, "<${name}"), part)
			}
		}
		$out
	}

	Translation : { text : Str, at : U64 }

	# The <tr> texts that read as English glosses, with their byte offsets in the body; a citation, an abbreviation, a
	# transliteration or an etymology's cognate is not one.
	translations : Str -> List(Translation)
	translations = |body| {
		parts = Str.split_on(body, "<tr ")
		var $at = Str.count_utf8_bytes(List.first(parts) ?? "")
		bytes = Str.to_utf8(body)
		var $out = []
		for part in List.drop_first(parts, 1) {
			start = $at
			$at = $at + 4 + Str.count_utf8_bytes(part)
			inner = match Str.split_first(part, ">") {
				Ok({ before: _, after }) => after
				Err(_) => ""
			}
			match Str.split_first(inner, "</tr>") {
				Ok({ before: content, after: _ }) => {
					raw = decode(strip(content))
					x = Str.trim(trim_end_punctuation(raw))
					# The 400 bytes before the gloss, as text: its last 50 letters show an etymology.
					from = if start > 400 start - 400 else 0
					window = Str.from_utf8_lossy(List.sublist(bytes, { start: from, len: start - from }))
					context = tail_ascii(strip(window), 50)
					# One word in brackets after a Greek word names its Latin equivalent: εἶμι (ibo), εἰμί (sum), ἔρχομαι (εἶμι ibo).
					latin = !Str.contains(x, " ") and (Str.starts_with(List.last(Str.split_on(context, " ")) ?? "", "(") or Str.ends_with(Str.trim(window), "</foreign>"))
					keep = Str.count_utf8_bytes(x) >= 2 and has_lower(x) and !bad(raw) and !etymology(context) and !latin and !List.any($out, |t| t.text == x)
					if keep and List.len($out) < 400 {
						$out = List.append($out, { text: x, at: start })
					}
				}
				Err(_) => {}
			}
		}
		$out
	}

	# Up to four senses: the first gloss of each top-level sense (A, B, C… or I, II…) when there are several, so a big
	# entry reads "pick up; count; say", then the next glosses in order. Perseus tags the paragraph of forms and
	# etymology that opens a big entry as a top-level sense and then repeats its label for the first real sense
	# (ἔχω, ποιέω, τίθημι: A … A); that paragraph's glosses ("check", from a cognate) are left out.
	first_senses : Str, List(Translation) -> List(Str)
	first_senses = |body, found| {
		labelled = sense_tops(body)
		var $tops = []
		var $all = found
		for (top, i) in List.map_with_index(labelled, |t, i| (t, i)) {
			match List.get(labelled, i + 1) {
				Ok(next) if next.label == top.label => {
					$all = List.keep_if($all, |t| t.at < top.at or t.at >= next.at)
				}
				_ => {
					$tops = List.append($tops, top.at)
				}
			}
		}
		tops = $tops
		all = $all
		var $picked = []
		if List.len(tops) > 1 {
			for (top, i) in List.map_with_index(tops, |t, i| (t, i)) {
				next = List.get(tops, i + 1) ?? 0
				last = i + 1 >= List.len(tops)
				hit = List.find_first(all, |t| t.at > top and (last or t.at < next))
				match hit {
					Ok(t) => if List.len($picked) < 4 and !List.contains($picked, t.text) {
						$picked = List.append($picked, t.text)
					}
					Err(_) => {}
				}
			}
		}
		for t in all {
			if List.len($picked) < 4 and !List.contains($picked, t.text) {
				$picked = List.append($picked, t.text)
			}
		}
		$picked
	}

	# The gloss each sense, at any level, opens with: LSJ's heading for that sense ("have, hold", "possess", "give"),
	# where the glosses after it translate quoted passages ("to have received", "having indulged").
	sense_heads : Str, List(Translation) -> List(Str)
	sense_heads = |body, all| {
		parts = Str.split_on(body, "<sense ")
		var $at = Str.count_utf8_bytes(List.first(parts) ?? "")
		var $starts = []
		for part in List.drop_first(parts, 1) {
			$starts = List.append($starts, $at)
			$at = $at + 7 + Str.count_utf8_bytes(part)
		}
		var $out = []
		for (start, i) in List.map_with_index($starts, |s, i| (s, i)) {
			end = List.get($starts, i + 1) ?? Str.count_utf8_bytes(body)
			match List.find_first(all, |t| t.at > start and t.at < end) {
				Ok(t) => if !List.contains($out, t.text) {
					$out = List.append($out, t.text)
				}
				Err(_) => {}
			}
		}
		$out
	}

	# The top-level senses' byte offsets, with their label and level ("A 1", "II 2").
	sense_tops : Str -> List({ at : U64, label : Str })
	sense_tops = |body| {
		parts = Str.split_on(body, "<sense ")
		var $at = Str.count_utf8_bytes(List.first(parts) ?? "")
		var $out = []
		for part in List.drop_first(parts, 1) {
			tag = match Str.split_first(part, ">") {
				Ok({ before, after: _ }) => before
				Err(_) => ""
			}
			level = if Str.contains(tag, "level=\"1\"") "1" else if Str.contains(tag, "level=\"2\"") "2" else ""
			if level != "" {
				$out = List.append($out, { at: $at, label: "${attribute(" ${tag}", "n")} ${level}" })
			}
			$at = $at + 7 + Str.count_utf8_bytes(part)
		}
		$out
	}

	# An entry with no English gloss: its text without citations and headword, Greek as Greek, cut to 90 characters.
	gist : Str -> Str
	gist = |body| {
		cleared = greek_elements(drop_first_element(drop_elements(body, "bibl"), "orth"))
		x = trim_start_punctuation(decode(strip(cleared)))
		if only_punctuation(x) {
			""
		} else {
			cs = points(Str.to_utf8(x))
			if List.len(cs) > 90 {
				cut = text(List.take_first(cs, 88))
				# Back to the last whole word.
				words = Str.split_on(cut, " ")
				Str.concat(Str.join_with(if List.len(words) > 1 List.drop_last(words, 1) else words, " "), "…")
			} else {
				x
			}
		}
	}

	drop_first_element : Str, Str -> Str
	drop_first_element = |body, name| match Str.split_first(body, "<${name}") {
		Ok({ before, after }) => match Str.split_first(after, "</${name}>") {
			Ok({ before: _, after: rest }) => Str.concat(before, rest)
			Err(_) => body
		}
		Err(_) => body
	}

	# <foreign lang="greek">, <quote lang="greek"> and <ref lang="greek"> hold Beta Code: write it as Greek.
	greek_elements : Str -> Str
	greek_elements = |body| {
		parts = Str.split_on(body, "lang=\"greek\"")
		var $out = List.first(parts) ?? ""
		for part in List.drop_first(parts, 1) {
			$out = Str.concat(Str.concat($out, "lang=\"\""), match Str.split_first(part, ">") {
				Ok({ before: rest_of_tag, after }) => match Str.split_first(after, "</") {
					Ok({ before: code, after: tail }) => "${rest_of_tag}>${beta(decode(strip(code)))}</${tail}"
					Err(_) => part
				}
				Err(_) => part
			})
		}
		$out
	}

	# The headword a cross-reference names: the first <ref> after a "v." or "=" label.
	reference : Str -> Str
	reference = |body| {
		var $found = ""
		for xr in List.drop_first(Str.split_on(body, "<xr"), 1) {
			if $found == "" {
				label = match Str.split_first(xr, "<lbl") {
					Ok({ before: _, after }) => match Str.split_first(after, ">") {
						Ok({ before: _, after: inner }) => match Str.split_first(inner, "</lbl>") {
							Ok({ before: l, after: _ }) => Str.trim(l)
							Err(_) => ""
						}
						Err(_) => ""
					}
					Err(_) => ""
				}
				if label == "v." or label == "=" {
					target = match Str.split_first(xr, "<ref") {
						Ok({ before: _, after }) => match Str.split_first(after, ">") {
							Ok({ before: _, after: inner }) => match Str.split_first(inner, "</ref>") {
								Ok({ before: code, after: _ }) => Str.trim(strip(code))
								Err(_) => ""
							}
							Err(_) => ""
						}
						Err(_) => ""
					}
					word = List.first(Str.split_on(trim_end_punctuation(target), " ")) ?? ""
					$found = beta(strip_digits(trim_end_punctuation(word)))
				}
			}
		}
		$found
	}

	# Tags removed, whitespace collapsed.
	strip : Str -> Str
	strip = |s| {
		var $out = []
		var $in_tag = Bool.False
		var $space = Bool.False
		for b in Str.to_utf8(s) {
			if $in_tag {
				if b == '>' {
					$in_tag = Bool.False
				}
			} else if b == '<' {
				$in_tag = Bool.True
			} else if b == ' ' or b == '\n' or b == '\t' or b == '\r' {
				$space = Bool.True
			} else {
				if $space and !List.is_empty($out) {
					$out = List.append($out, ' ')
				}
				$space = Bool.False
				$out = List.append($out, b)
			}
		}
		Str.from_utf8_lossy($out)
	}

	decode : Str -> Str
	decode = |s| Str.replace_each(Str.replace_each(Str.replace_each(Str.replace_each(Str.replace_each(s, "&lt;", "<"), "&gt;", ">"), "&quot;", "\""), "&apos;", "'"), "&amp;", "&")

	trim_end_punctuation : Str -> Str
	trim_end_punctuation = |s| {
		bytes = Str.to_utf8(Str.trim(s))
		var $end = List.len(bytes)
		while $end > 0 and List.contains([',', ';', ':', '.'], List.get(bytes, $end - 1) ?? 0) {
			$end = $end - 1
		}
		Str.from_utf8_lossy(List.take_first(bytes, $end))
	}

	trim_start_punctuation : Str -> Str
	trim_start_punctuation = |s| {
		var $rest = s
		var $going = Bool.True
		while $going {
			next = List.fold([" ", ",", ".", ":", ";", "—", "-"], $rest, |acc, p| Str.drop_prefix(acc, p))
			$going = next != $rest
			$rest = next
		}
		$rest
	}

	only_punctuation : Str -> Bool
	only_punctuation = |s| List.all(Str.to_utf8(s), |b| b == '=' or b == ',' or b == '.' or b == ' ')

	tail_ascii : Str, U64 -> Str
	tail_ascii = |s, n| {
		ascii = List.keep_if(Str.to_utf8(s), |b| b < 128)
		Str.from_utf8_lossy(List.take_last(ascii, n))
	}

	has_lower : Str -> Bool
	has_lower = |s| List.any(Str.to_utf8(s), |b| b >= 'a' and b <= 'z')

	is_upper : U8 -> Bool
	is_upper = |b| b >= 'A' and b <= 'Z'

	is_lower : U8 -> Bool
	is_lower = |b| b >= 'a' and b <= 'z'

	# Not a gloss: transliterations and other languages' accented letters, brackets and slashes, German or Italian words,
	# an author's abbreviation ("Il. A", "Pl. R"), a stem or suffix (-ος), an ellipsis, or a bare abbreviation, accented
	# or not ("Aër.", Hippocrates' Airs).
	bad : Str -> Bool
	bad = |raw| {
		marked = List.any(points(Str.to_utf8("āēīōūṛṇṃḥśṣáéíóúàèìòù()/*[]_")), |c| List.contains(points(Str.to_utf8(raw)), c))
		words = Str.split_on(Str.from_utf8_lossy(List.map(Str.to_utf8(raw), |b| if is_upper(b) or is_lower(b) b else ' ')), " ")
		foreign = List.any(words, |w| List.contains(["von", "di", "der", "und", "des"], w))
		bytes = Str.to_utf8(raw)
		n = List.len(bytes)
		var $abbreviation = Bool.False
		var $i = 0
		while $i < n {
			if is_upper(List.get(bytes, $i) ?? 0) {
				var $j = $i + 1
				while $j < n and is_lower(List.get(bytes, $j) ?? 0) {
					$j = $j + 1
				}
				if (List.get(bytes, $j) ?? 0) == '.' {
					k = if (List.get(bytes, $j + 1) ?? 0) == ' ' $j + 2 else $j + 1
					if is_upper(List.get(bytes, k) ?? 0) {
						$abbreviation = Bool.True
					}
				}
			}
			$i = $i + 1
		}
		first = List.first(bytes) ?? 0
		last = List.last(bytes) ?? 0
		dashed = first == '-' or last == '-'
		ellipsis = Str.contains(raw, "..")
		bare_abbreviation = is_upper(first) and last == '.' and List.all(List.drop_last(List.drop_first(bytes, 1), 1), |b| is_upper(b) or is_lower(b) or b >= 128)
		# "Il. 5", "Th.1"
		var $j2 = 1
		while $j2 < n and is_lower(List.get(bytes, $j2) ?? 0) {
			$j2 = $j2 + 1
		}
		after_dot = if (List.get(bytes, $j2 + 1) ?? 0) == ' ' $j2 + 2 else $j2 + 1
		next = List.get(bytes, after_dot) ?? 0
		cited = is_upper(first) and $j2 > 1 and (List.get(bytes, $j2) ?? 0) == '.' and next >= '0' and next <= '9'
		marked or foreign or $abbreviation or dashed or ellipsis or bare_abbreviation or cited
	}

	# The text just before a gloss belongs to an etymology: a cognate in another language, "cf.", a reduplication.
	etymology : Str -> Bool
	etymology = |before| {
		languages = ["Skt", "Lat", "Goth", "Lith", "Av", "Zd", "Arm", "Hitt", "OIr", "OE", "OHG", "Germ", "Slav", "Sanskr", "Engl"]
		words = Str.split_on(Str.from_utf8_lossy(List.map(Str.to_utf8(before), |b| if is_upper(b) or is_lower(b) or b == '.' b else ' ')), " ")
		cognate = List.any(words, |w| List.any(languages, |l| w == "${l}." or Str.starts_with(w, "${l}.")))
		cognate or Str.contains(before, "cf.") or Str.contains(before, "Cf.") or Str.contains(before, "redupl") or Str.ends_with(Str.trim(before), "from")
	}

	# ---------- Headwords ----------

	Headword : { lemma : Str, lemma_normalized : Str, definitions : Str, short : Str, resolved : Bool, reordered : Bool }

	Group : { lemma : Str, lemma_normalized : Str, senses : List(Str), heads : List(Str), picks : List(Str), short : Str, see : Str, usage : Str }

	# lsj.db's rows, in the LSJ's (alphabetical) order. Homographs (λύω¹, λύω²) share a row: the largest entry's short
	# definition and cross-reference, every entry's glosses (the largest entry's first). An entry with no gloss whose text
	# is a bare cross-reference ("v. ψαθυρός", "= εἷς") or short takes the short definition of the entry it names: that
	# headword, or else the first with its lookup key that has glosses. A short definition is then led by the meaning the
	# generated works use (corpus_short), the referring lemma's for a cross-reference. `definitions` is the glosses as a
	# JSON array, or else the short definition; a headword with neither is left out.
	headwords : List(Entry), Usage -> List(Headword)
	headwords = |all, counts| {
		var $positions = Dict.empty()
		var $lemmas = []
		for (e, i) in List.map_with_index(all, |e, i| (e, i)) {
			match Dict.get($positions, e.lemma) {
				Ok(found) => {
					$positions = Dict.insert($positions, e.lemma, List.append(found, i))
				}
				Err(_) => {
					$positions = Dict.insert($positions, e.lemma, [i])
					$lemmas = List.append($lemmas, e.lemma)
				}
			}
		}
		var $groups = []
		var $by_key = Dict.empty()
		for lemma in $lemmas {
			homographs = List.keep_oks(Dict.get($positions, lemma) ?? [], |i| List.get(all, i))
			largest = largest_entry(homographs)
			with_short = largest_entry(List.keep_if(homographs, |e| e.short != ""))
			key = normalize(lemma)
			$by_key = Dict.insert($by_key, key, List.append(Dict.get($by_key, key) ?? [], List.len($groups)))
			$groups = List.append($groups, {
				lemma,
				lemma_normalized: key,
				senses: merged_senses(homographs),
				heads: with_short.map_ok(|e| e.heads) ?? [],
				picks: with_short.map_ok(|e| e.picks) ?? [],
				short: with_short.map_ok(|e| e.short) ?? "",
				see: largest.map_ok(|e| e.see) ?? "",
				usage: if Dict.contains(counts, "=${lemma}") "=${lemma}" else if Dict.contains(counts, "~${key}") "~${key}" else "",
			})
		}
		var $out = []
		for g in $groups {
			bare = g.see != "" and List.is_empty(g.senses) and (g.short == "" or Str.count_utf8_bytes(g.short) < 30 or Str.starts_with(g.short, "v.") or Str.starts_with(g.short, "V.") or Str.starts_with(g.short, "="))
			named = if bare referenced(List.keep_oks(Dict.get($by_key, normalize(g.see)) ?? [], |i| List.get($groups, i)), g.see) else Err(NotBare)
			(short, lsj) = match named {
				Ok(t) => (corpus_short(t, counts, if g.usage == "" t.usage else g.usage), t.short)
				Err(_) => (corpus_short(g, counts, g.usage), g.short)
			}
			if short != "" {
				definitions = if List.is_empty(g.senses) "[${json_string(short)}]" else "[${Str.join_with(List.map(g.senses, json_string), ",")}]"
				$out = List.append($out, { lemma: g.lemma, lemma_normalized: g.lemma_normalized, definitions, short, resolved: lsj != g.short, reordered: short != lsj })
			}
		}
		$out
	}

	# The largest entry, the first of equals.
	largest_entry : List(Entry) -> Try(Entry, [Empty])
	largest_entry = |list| List.fold(list, Err(Empty), |best, e| match best {
		Ok(b) => if e.size > b.size Ok(e) else best
		Err(_) => Ok(e)
	})

	# Every gloss of the homographs once, ordered by the largest entry it appears in, then by its place there.
	merged_senses : List(Entry) -> List(Str)
	merged_senses = |homographs| {
		var $best = Dict.empty()
		for e in homographs {
			for (gloss, k) in List.map_with_index(e.senses, |s, k| (s, k)) {
				better = match Dict.get($best, gloss) {
					Ok(b) => e.size > b.size or (e.size == b.size and k < b.k)
					Err(_) => Bool.True
				}
				if better {
					$best = Dict.insert($best, gloss, { size: e.size, k })
				}
			}
		}
		ranked = List.sort_with(Dict.to_list($best), |(a, x), (b, y)|
			if x.size != y.size {
				if x.size > y.size Before else After
			} else if x.k != y.k {
				if x.k < y.k Before else After
			} else {
				compare_bytes(a, b)
			})
		List.map(ranked, |(gloss, _)| gloss)
	}

	# The headword a cross-reference names: the headword itself, else one with its lookup key, preferring those with
	# glosses, then the first. A headword that is itself only a cross-reference is not followed.
	referenced : List(Group), Str -> Try(Group, [NotFound])
	referenced = |candidates, see| {
		usable = List.keep_if(candidates, |t| t.short != "" and (t.see == "" or !List.is_empty(t.senses)))
		rank = |t| (if t.lemma == see 0 else 2) + (if List.is_empty(t.senses) 1 else 0)
		List.fold(usable, Err(NotFound), |found, t| match found {
			Ok(b) => if rank(t) < rank(b) Ok(t) else found
			Err(_) => Ok(t)
		})
	}

	# ---------- Corpus usage ----------

	# How often the generated works gloss a lemma with an English stem: "=<lemma>\t<stem>" by OGA's lemma,
	# "~<lookup key>\t<stem>" by its lookup key, and "=<lemma>" and "~<lookup key>" for its glossed tokens. A gloss counts
	# its head word, the last of its `words`: "has-come" is come, "is-able" able, "of-the-city" city, "the" the.
	Usage : Dict(Str, U64)

	usage : List((Str, Str)) -> Usage
	usage = |pairs| {
		var $counts = Dict.empty()
		for (lemma, gloss) in pairs {
			match List.last(words(gloss)) {
				Ok(head) => {
					for k in ["=${lemma}", "~${normalize(lemma)}"] {
						$counts = Dict.insert($counts, k, (Dict.get($counts, k) ?? 0) + 1)
						key = "${k}\t${head.stem}"
						$counts = Dict.insert($counts, key, (Dict.get($counts, key) ?? 0) + 1)
					}
				}
				Err(_) => {}
			}
		}
		$counts
	}

	# LSJ orders senses historically, so its first ones can be rare, poetic or etymological (λέγω "pick up", εἰμί
	# "exist"). Where the generated works gloss the lemma (`usage`, its key prefix), the short definition leads with the
	# LSJ gloss closest to how they use it:
	#   1. the English stem the works use most for the lemma among the stems of its LSJ glosses (ἔχω: have; δίδωμι:
	#      give), if at least two of its tokens are glossed with it;
	#   2. of the LSJ glosses holding that stem whose every word the works use for the lemma at least twice ("give", not
	#      "give freely"), the one LSJ does not doubt ("hand" over "hand?"), then the one with the fewest function words
	#      but an infinitive's "to" ("believe" over "believe that", "see" over "do you see"), then the fewest inflected
	#      words ("to be" over "is"), then a sense's heading (the gloss a sense opens with, "come") over a quoted passage's
	#      ("have come"), then the most uses of its words ("have, hold" over "to have"), then the fewest words, then the
	#      first.
	# The entry's first senses follow in the LSJ's order, leaving out one the lead already says; four at most. A lemma
	# the works do not gloss, or with no such gloss, keeps the LSJ's order.
	corpus_short : Group, Usage, Str -> Str
	corpus_short = |g, counts, prefix|
		if prefix == "" or List.is_empty(g.senses) {
			g.short
		} else {
			count = |stem| Dict.get(counts, "${prefix}\t${stem}") ?? 0
			top = List.fold(g.senses, { stem: "", n: 0 }, |best, gloss| List.fold(words(gloss), best, |b, w| {
				n = count(w.stem)
				if n > b.n { stem: w.stem, n } else b
			}))
			measured = List.map_with_index(g.senses, |gloss, i| {
				ws = words(gloss)
				plain = ascii_words(gloss)
				function = List.len(List.keep_if(plain, |w| List.contains(function_words, irregular_or_self(w)))) - (if List.first(plain) == Ok("to") 1 else 0)
				{
					gloss,
					i,
					ws,
					unused: List.len(List.keep_if(ws, |w| count(w.stem) < 2)),
					doubted: if Str.contains(gloss, "?") 1 else 0,
					function,
					inflected: List.len(List.keep_if(ws, |w| w.inflected)),
					quoted: if List.contains(g.heads, gloss) 0 else 1,
					uses: List.fold(ws, 0, |sum, w| count(w.stem) + sum),
				}
			})
			candidates = List.keep_if(measured, |x| x.unused == 0 and List.any(x.ws, |w| w.stem == top.stem))
			if top.n < 2 or List.is_empty(candidates) {
				g.short
			} else {
				better = |x, y|
					if x.doubted != y.doubted {
						x.doubted < y.doubted
					} else if x.function != y.function {
						x.function < y.function
					} else if x.inflected != y.inflected {
						x.inflected < y.inflected
					} else if x.quoted != y.quoted {
						x.quoted < y.quoted
					} else if x.uses != y.uses {
						x.uses > y.uses
					} else if List.len(x.ws) != List.len(y.ws) {
						List.len(x.ws) < List.len(y.ws)
					} else {
						x.i < y.i
					}
				lead = List.fold(candidates, List.first(candidates) ?? { gloss: "", i: 0, ws: [], unused: 0, doubted: 0, function: 0, inflected: 0, quoted: 0, uses: 0 }, |b, x| if better(x, b) x else b)
				said = List.map(lead.ws, |w| w.stem)
				rest = List.keep_if(g.picks, |p| {
					ws = words(p)
					p != lead.gloss and !(!List.is_empty(ws) and List.all(ws, |w| List.contains(said, w.stem)))
				})
				Str.join_with(List.take_first(List.prepend(rest, lead.gloss), 4), "; ")
			}
		}

	irregular_or_self : Str -> Str
	irregular_or_self = |w| {
		base = irregular(w)
		if base == "" w else base
	}

	Word : { word : Str, stem : Str, inflected : Bool }

	# A gloss's English words, each once, with their stems: "gave", "giving", "given" and "gives" are all giv, "men" is
	# man. Function words ("the", "of", "will", "he") are left out unless the gloss has nothing else ("the", "and").
	words : Str -> List(Word)
	words = |gloss| {
		all = List.map(ascii_words(gloss), english_word)
		content = List.keep_if(all, |w| !List.contains(function_words, w.word))
		var $out = []
		for w in if List.is_empty(content) all else content {
			if !List.any($out, |o| o.stem == w.stem) {
				$out = List.append($out, w)
			}
		}
		$out
	}

	function_words : List(Str)
	function_words = ["a", "an", "the", "of", "to", "in", "on", "at", "by", "for", "with", "from", "into", "upon", "unto", "and", "or", "but", "nor", "not", "no", "as", "so", "than", "then", "that", "this", "these", "those", "there", "here", "it", "he", "she", "they", "we", "you", "me", "my", "our", "us", "your", "thy", "thee", "thou", "who", "whom", "whose", "which", "what", "when", "where", "while", "how", "why", "if", "because", "will", "shall", "would", "should", "can", "could", "may", "might", "must", "let", "oh", "one", "ones", "thing", "things", "up", "down", "out", "off", "away", "back"]

	# Lower-case runs of two or more ASCII letters.
	ascii_words : Str -> List(Str)
	ascii_words = |s| {
		var $out = []
		var $word = []
		for b in List.append(Str.to_utf8(s), ' ') {
			c = if b >= 'A' and b <= 'Z' b + 32 else b
			if c >= 'a' and c <= 'z' {
				$word = List.append($word, c)
			} else {
				if List.len($word) >= 2 {
					$out = List.append($out, Str.from_utf8_lossy($word))
				}
				$word = []
			}
		}
		$out
	}

	english_word : Str -> Word
	english_word = |w| {
		base = irregular(w)
		if base != "" {
			{ word: base, stem: drop_e(base), inflected: Bool.True }
		} else {
			cut = suffixless(w)
			{ word: w, stem: drop_e(cut), inflected: cut != w }
		}
	}

	# Regular endings: -ies, -ing, -ed, -es after a sibilant, -s.
	suffixless : Str -> Str
	suffixless = |w| {
		n = Str.count_utf8_bytes(w)
		if n > 4 and Str.ends_with(w, "ies") {
			Str.concat(drop_bytes(w, 3), "y")
		} else if n > 5 and Str.ends_with(w, "ing") {
			undouble(drop_bytes(w, 3))
		} else if n > 4 and Str.ends_with(w, "ed") {
			undouble(drop_bytes(w, 2))
		} else if n > 4 and List.any(["ches", "shes", "sses", "xes", "zes"], |e| Str.ends_with(w, e)) {
			drop_bytes(w, 2)
		} else if n > 3 and Str.ends_with(w, "s") and !List.any(["ss", "us", "is"], |e| Str.ends_with(w, e)) {
			drop_bytes(w, 1)
		} else {
			w
		}
	}

	drop_bytes : Str, U64 -> Str
	drop_bytes = |w, k| Str.from_utf8_lossy(List.drop_last(Str.to_utf8(w), k))

	# "runn" (running) is run; "call" and "pass" keep theirs.
	undouble : Str -> Str
	undouble = |w| {
		b = Str.to_utf8(w)
		n = List.len(b)
		last = List.get(b, n - 1) ?? 0
		if n >= 3 and last == (List.get(b, n - 2) ?? 0) and !List.contains(['l', 's', 'e', 'o'], last) drop_bytes(w, 1) else w
	}

	drop_e : Str -> Str
	drop_e = |w| if Str.count_utf8_bytes(w) > 3 and Str.ends_with(w, "e") and !Str.ends_with(w, "ee") drop_bytes(w, 1) else w

	# The base of an irregular form, or "".
	irregular : Str -> Str
	irregular = |w| match w {
		"is" | "am" | "are" | "was" | "were" | "been" | "being" => "be"
		"has" | "had" | "having" => "have"
		"does" | "did" | "done" | "doing" => "do"
		"went" | "gone" | "goes" | "going" => "go"
		"came" | "comes" | "coming" => "come"
		"gave" | "given" | "gives" | "giving" => "give"
		"took" | "taken" | "takes" | "taking" => "take"
		"saw" | "seen" | "sees" | "seeing" => "see"
		"knew" | "known" | "knows" | "knowing" => "know"
		"made" | "makes" | "making" => "make"
		"said" | "says" | "saying" => "say"
		"spoke" | "spoken" => "speak"
		"told" => "tell"
		"led" => "lead"
		"brought" => "bring"
		"held" => "hold"
		"found" => "find"
		"became" => "become"
		"began" | "begun" => "begin"
		"sent" => "send"
		"stood" => "stand"
		"wrote" | "written" => "write"
		"ran" => "run"
		"fell" | "fallen" => "fall"
		"ate" | "eaten" => "eat"
		"drank" | "drunk" => "drink"
		"thought" => "think"
		"sought" => "seek"
		"taught" => "teach"
		"fought" => "fight"
		"bought" => "buy"
		"felt" => "feel"
		"kept" => "keep"
		"met" => "meet"
		"heard" => "hear"
		"paid" => "pay"
		"sat" => "sit"
		"struck" | "stricken" => "strike"
		"chose" | "chosen" => "choose"
		"rose" | "risen" => "rise"
		"drove" | "driven" => "drive"
		"bore" | "borne" | "born" => "bear"
		"slew" | "slain" => "slay"
		"threw" | "thrown" => "throw"
		"grew" | "grown" => "grow"
		"died" | "dying" => "die"
		"lying" => "lie"
		"men" => "man"
		"women" => "woman"
		"children" => "child"
		"feet" => "foot"
		"brethren" => "brother"
		"him" | "his" => "he"
		"her" | "hers" => "she"
		"them" | "their" | "theirs" => "they"
		"its" => "it"
		"mine" => "me"
		"yours" => "you"
		"himself" | "herself" | "itself" | "themselves" | "myself" | "yourself" | "yourselves" | "ourselves" | "oneself" => "self"
		_ => ""
	}

	compare_bytes : Str, Str -> [Before, Same, After]
	compare_bytes = |a, b| {
		x = Str.to_utf8(a)
		y = Str.to_utf8(b)
		var $i = 0
		while $i < List.len(x) and $i < List.len(y) and List.get(x, $i) == List.get(y, $i) {
			$i = $i + 1
		}
		p = List.get(x, $i) ?? 0
		q = List.get(y, $i) ?? 0
		if $i == List.len(x) and $i == List.len(y) Same else if $i == List.len(x) Before else if $i == List.len(y) After else if p < q Before else After
	}

	# ---------- SQL ----------

	sql_text : Str -> Str
	sql_text = |s| "'${Str.replace_each(s, "'", "''")}'"

	json_string : Str -> Str
	json_string = |s| {
		var $out = []
		for b in Str.to_utf8(s) {
			$out = List.concat($out, match b {
				'"' => ['\\', '"']
				'\\' => ['\\', '\\']
				'\n' => ['\\', 'n']
				'\t' => ['\\', 't']
				'\r' => ['\\', 'r']
				_ => if b < 32 [] else [b]
			})
		}
		"\"${Str.from_utf8_lossy($out)}\""
	}

	# ---------- Opera Graeca Adnotata tags ----------

	Analysis : { pos : Str, morphology : Str, tense : Str, voice : Str, mood : Str, person : Str, number : Str, case_name : Str, gender : Str, degree : Str }

	# An AGDT tag (OGA's XPOS, e.g. v3spia---) in morph.db's words: the part of speech, a Diogenes-style summary
	# ("aor ind act 3rd sg", "masc acc sg", "pres part act masc nom sg"), and each feature spelled out.
	analysis : Str -> Analysis
	analysis = |xpos| {
		t = Str.to_utf8(xpos)
		at = |i| List.get(t, i) ?? '-'
		participle = at(0) == 'v' and at(4) == 'p'
		pos = match at(0) {
			'n' => "noun"
			'v' => if participle "participle" else "verb"
			'a' => "adj"
			'd' => "adv"
			'l' => "article"
			'g' => "particle"
			'c' => "conj"
			'r' => "prep"
			'p' => "pron"
			'm' => "numeral"
			'i' => "exclam"
			'e' => "exclam"
			_ => ""
		}
		person = match at(1) {
			'1' => ("1st", "1st")
			'2' => ("2nd", "2nd")
			'3' => ("3rd", "3rd")
			_ => ("", "")
		}
		number = match at(2) {
			's' => ("sg", "singular")
			'p' => ("pl", "plural")
			'd' => ("dual", "dual")
			_ => ("", "")
		}
		tense = match at(3) {
			'p' => ("pres", "present")
			'i' => ("imperf", "imperfect")
			'r' => ("perf", "perfect")
			'l' => ("plupf", "pluperfect")
			't' => ("futperf", "future perfect")
			'f' => ("fut", "future")
			'a' => ("aor", "aorist")
			_ => ("", "")
		}
		mood = match at(4) {
			'i' => ("ind", "indicative")
			's' => ("subj", "subjunctive")
			'o' => ("opt", "optative")
			'n' => ("inf", "infinitive")
			'm' => ("imperat", "imperative")
			'p' => ("part", "")
			_ => ("", "")
		}
		voice = match at(5) {
			'a' => ("act", "active")
			'm' => ("mid", "middle")
			'p' => ("pass", "passive")
			'e' => ("mp", "middle/passive")
			_ => ("", "")
		}
		gender = match at(6) {
			'm' => ("masc", "masculine")
			'f' => ("fem", "feminine")
			'n' => ("neut", "neuter")
			_ => ("", "")
		}
		case_name = match at(7) {
			'n' => ("nom", "nominative")
			'g' => ("gen", "genitive")
			'd' => ("dat", "dative")
			'a' => ("acc", "accusative")
			'v' => ("voc", "vocative")
			_ => ("", "")
		}
		degree = match at(8) {
			'c' => ("comp", "comparative")
			's' => ("superl", "superlative")
			_ => ("", "")
		}
		short = |(s, _)| s
		long = |(_, l)| l
		parts = if participle {
			[short(tense), "part", short(voice), short(gender), short(case_name), short(number)]
		} else if at(0) == 'v' {
			[short(tense), short(mood), short(voice), short(person), short(number)]
		} else {
			[short(gender), short(case_name), short(number), short(degree)]
		}
		summary = Str.join_with(List.keep_if(parts, |p| p != ""), " ")
		{
			pos,
			morphology: if summary == "" (if pos == "" "" else "indeclform (${pos})") else summary,
			tense: long(tense),
			voice: long(voice),
			mood: long(mood),
			person: long(person),
			number: long(number),
			case_name: long(case_name),
			gender: long(gender),
			degree: long(degree),
		}
	}
}


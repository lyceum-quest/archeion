# JSON passed through as text: the members of an object as their raw values, so a request's `state` or Jev's
# `answers` reach the other side unchanged, whatever shape they have. Values are not validated beyond their nesting;
# whoever reads them decodes them.
RawJson :: [].{

	# The members of the JSON object `text`, each key with its value's raw text, in order.
	members : Str -> Try(List((Str, Str)), Str)
	members = |text| {
		bytes = Str.to_utf8(text)
		len = List.len(bytes)
		var $i = skip_space(bytes, 0)
		if List.get(bytes, $i) != Ok('{') {
			return Err("expected a JSON object")
		}
		$i = skip_space(bytes, $i + 1)
		var $found = []
		if List.get(bytes, $i) == Ok('}') {
			$i = $i + 1
		} else {
			var $more = Bool.True
			while $more {
				if List.get(bytes, $i) != Ok('"') {
					return Err("expected a member name at byte ${$i.to_str()}")
				}
				key_end = string_end(bytes, $i)?
				key = decode_string(slice(bytes, $i, key_end))?
				$i = skip_space(bytes, key_end)
				if List.get(bytes, $i) != Ok(':') {
					return Err("expected ':' after \"${key}\"")
				}
				start = skip_space(bytes, $i + 1)
				end = value_end(bytes, start)?
				$found = List.append($found, (key, slice(bytes, start, end)))
				$i = skip_space(bytes, end)
				match List.get(bytes, $i) {
					Ok(',') => {
						$i = skip_space(bytes, $i + 1)
					}
					Ok('}') => {
						$i = $i + 1
						$more = Bool.False
					}
					_ => return Err("expected ',' or '}' after \"${key}\"")
				}
			}
		}
		if skip_space(bytes, $i) != len {
			return Err("unexpected text after the JSON object")
		}
		Ok($found)
	}

	# The raw value of member `key`.
	get : List((Str, Str)), Str -> Try(Str, [Missing(Str)])
	get = |found, key|
		match List.find_first(found, |(name, _)| name == key) {
			Ok((_, value)) => Ok(value)
			Err(_) => Err(Missing(key))
		}

	# The JSON string literal of `value`.
	string : Str -> Str
	string = |value| {
		escaped = value
			.replace_each("\\", "\\\\")
			.replace_each("\"", "\\\"")
			.replace_each("\n", "\\n")
			.replace_each("\r", "\\r")
			.replace_each("\t", "\\t")
		"\"${escaped}\""
	}

	# The text of the JSON string literal `raw`.
	decode_string : Str -> Try(Str, Str)
	decode_string = |raw| {
		decoded : Try(Str, _)
		decoded = Json.parse(raw)
		match decoded {
			Ok(value) => Ok(value)
			Err(_) => Err("expected a JSON string, found ${raw}")
		}
	}

	# An object of `pairs` whose values are raw JSON.
	object : List((Str, Str)) -> Str
	object = |pairs| "{${Str.join_with(List.map(pairs, |(key, value)| "${string(key)}:${value}"), ",")}}"

	# `value` as a JSON number with at most `places` decimals (no exponent, no trailing zeros).
	number : F64, U64 -> Str
	number = |value, places| {
		var $scale = 1.0
		var $n = 0
		while $n < places {
			$scale = $scale * 10.0
			$n = $n + 1
		}
		scaled = F64.round_to_i64_try(F64.abs(value) * $scale) ?? 0
		unit = F64.round_to_i64_try($scale) ?? 1
		whole = I64.to_str(scaled // unit)
		digits = I64.to_str(scaled % unit)
		padded = Str.concat(Str.repeat("0", places - Str.count_utf8_bytes(digits)), digits)
		fraction = trim_zeros(padded)
		sign = if value < 0.0 and scaled != 0 "-" else ""
		if fraction == "" "${sign}${whole}" else "${sign}${whole}.${fraction}"
	}
}

trim_zeros : Str -> Str
trim_zeros = |text| {
	var $out = text
	while Str.ends_with($out, "0") {
		$out = Str.drop_suffix($out, "0")
	}
	$out
}

slice : List(U8), U64, U64 -> Str
slice = |bytes, start, end| Str.from_utf8_lossy(List.sublist(bytes, { start, len: end - start }))

skip_space : List(U8), U64 -> U64
skip_space = |bytes, from| {
	var $i = from
	while List.get(bytes, $i).map_ok(|b| b == ' ' or b == '\n' or b == '\r' or b == '\t') == Ok(Bool.True) {
		$i = $i + 1
	}
	$i
}

# The index after the string literal that starts at `start`.
string_end : List(U8), U64 -> Try(U64, Str)
string_end = |bytes, start| {
	var $i = start + 1
	while Bool.True {
		match List.get(bytes, $i) {
			Ok('\\') => {
				$i = $i + 2
			}
			Ok('"') => return Ok($i + 1)
			Ok(_) => {
				$i = $i + 1
			}
			Err(_) => return Err("unterminated string")
		}
	}
	Err("unterminated string")
}

# The index after the value that starts at `start`: a string, an object or array (to its matching bracket), or a
# number, true, false or null.
value_end : List(U8), U64 -> Try(U64, Str)
value_end = |bytes, start|
	match List.get(bytes, start) {
		Ok('"') => string_end(bytes, start)
		Ok(open) if open == '{' or open == '[' => {
			var $depth = 0
			var $i = start
			while Bool.True {
				match List.get(bytes, $i) {
					Ok('"') => {
						$i = string_end(bytes, $i)?
					}
					Ok(b) if b == '{' or b == '[' => {
						$depth = $depth + 1
						$i = $i + 1
					}
					Ok(b) if b == '}' or b == ']' => {
						$depth = $depth - 1
						$i = $i + 1
						if $depth == 0 {
							return Ok($i)
						}
					}
					Ok(_) => {
						$i = $i + 1
					}
					Err(_) => return Err("unterminated object or array")
				}
			}
			Err("unterminated object or array")
		}
		Ok(_) => {
			var $i = start
			while List.get(bytes, $i).map_ok(|b| b != ',' and b != '}' and b != ']' and b != ' ' and b != '\n' and b != '\r' and b != '\t') == Ok(Bool.True) {
				$i = $i + 1
			}
			if $i == start Err("expected a value at byte ${start.to_str()}") else Ok($i)
		}
		Err(_) => Err("expected a value at the end of the text")
	}

# The rows of a CSV text (RFC 4180: quoted fields may hold commas, newlines and doubled quotes), as Pleiades'
# dumps write them.
Csv :: [].{

	rows : Str -> List(List(Str))
	rows = |text| {
		bytes = Str.to_utf8(text)
		var $rows = []
		var $row = []
		var $field = []
		var $quoted = Bool.False
		var $i = 0
		n = List.len(bytes)
		while $i < n {
			b = List.get(bytes, $i) ?? 0
			if $quoted {
				if b == '"' {
					if List.get(bytes, $i + 1) == Ok('"') {
						$field = List.append($field, '"')
						$i = $i + 1
					} else {
						$quoted = Bool.False
					}
				} else {
					$field = List.append($field, b)
				}
			} else if b == '"' {
				$quoted = Bool.True
			} else if b == ',' {
				$row = List.append($row, Str.from_utf8_lossy($field))
				$field = []
			} else if b == '\n' {
				$row = List.append($row, Str.from_utf8_lossy($field))
				$rows = List.append($rows, $row)
				$row = []
				$field = []
			} else if b != '\r' {
				$field = List.append($field, b)
			}
			$i = $i + 1
		}
		if !List.is_empty($field) or !List.is_empty($row) {
			$rows = List.append($rows, List.append($row, Str.from_utf8_lossy($field)))
		}
		$rows
	}

	# The column of `header` named `name`, for `cell`.
	column : List(Str), Str -> U64
	column = |header, name| List.find_first_index(header, |h| h == name) ?? 9999

	cell : List(Str), U64 -> Str
	cell = |row, index| List.get(row, index) ?? ""
}

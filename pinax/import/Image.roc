# The pixel size of a JPEG or PNG, read from its header (media records state the size of their source_url).
Image :: [].{

	size : List(U8) -> Try((U64, U64), [Unknown])
	size = |bytes|
		match bytes {
			[0x89, 'P', 'N', 'G', ..] => Ok((be32(bytes, 16), be32(bytes, 20)))
			[0xFF, 0xD8, ..] => jpeg(bytes, 2)
			_ => Err(Unknown)
		}
}

# The frame header (SOF0-SOF15 but DHT, JPG and DAC) of a JPEG, from segment `at`.
jpeg : List(U8), U64 -> Try((U64, U64), [Unknown])
jpeg = |bytes, start| {
	var $i = start
	while $i + 9 < List.len(bytes) {
		if List.get(bytes, $i) != Ok(0xFF) {
			return Err(Unknown)
		}
		marker = List.get(bytes, $i + 1) ?? 0
		if marker == 0xFF {
			$i = $i + 1
		} else if marker >= 0xC0 and marker <= 0xCF and marker != 0xC4 and marker != 0xC8 and marker != 0xCC {
			return Ok((be16(bytes, $i + 7), be16(bytes, $i + 5)))
		} else if marker == 0xD8 or marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7) {
			$i = $i + 2
		} else {
			$i = $i + 2 + be16(bytes, $i + 2)
		}
	}
	Err(Unknown)
}

be16 : List(U8), U64 -> U64
be16 = |bytes, i| U8.to_u64(List.get(bytes, i) ?? 0) * 256 + U8.to_u64(List.get(bytes, i + 1) ?? 0)

be32 : List(U8), U64 -> U64
be32 = |bytes, i| be16(bytes, i) * 65536 + be16(bytes, i + 2)

# regal ignore:prefer-snake-case,opa-fmt
package policy.file_test

import rego.v1

import data.policy.file

test_byte_sizes if {
	file.B == 1
	file.KB == 1024
	file.MB == 1048576
	file.GB == 1073741824
	file.TB == 1099511627776
}

test_format_bytes_bytes if {
	file.format_bytes(500) == "500 Bytes"
	file.format_bytes(0) == "0 Bytes"
}

test_format_bytes_kb if {
	file.format_bytes(1500) == "1.46 KB"
	file.format_bytes(2500) == "2.44 KB"
}

test_format_bytes_mb if {
	file.format_bytes(1500000) == "1.43 MB"
	file.format_bytes(3000000) == "2.86 MB"
}

test_format_bytes_gb if {
	file.format_bytes(1500000000) == "1.40 GB"
	file.format_bytes(4000000000) == "3.73 GB"
}

test_format_bytes_exact_multiples if {
	file.format_bytes(500 * file.MB) == "500.00 MB"
	file.format_bytes(2 * file.GB) == "2.00 GB"
	file.format_bytes(10 * file.KB) == "10.00 KB"
}

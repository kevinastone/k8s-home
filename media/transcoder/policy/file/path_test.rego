# regal ignore:opa-fmt
package policy.file_test

import rego.v1

import data.policy.file

test_basename if {
	file.basename("path/to/file.txt") == "file.txt"
	file.basename("file.txt") == "file.txt"
}

test_extension if {
	file.extension("path/to/file.txt") == "txt"
	file.extension("file.TXT") == "txt"
}

test_error_on_missing_input_extension if {
	file.error["No file extension found in input filepath"] with input as {
		"filepath": "movie",
		"output_filepath": "",
	}
}

test_error_on_missing_output_extension if {
	file.error["No file extension found in resolved output filepath: custom/path"] with input as {
		"filepath": "movie.mkv",
		"output_filepath": "custom/path",
	}
}

test_final_output_filepath_default if {
	file.final_output_filepath == "incoming/movie.mkv" with input as {
		"filepath": "incoming/movie.mkv",
		"output_filepath": "",
	}
}

test_final_output_filepath_directory if {
	file.final_output_filepath == "Output/movie.mkv" with input as {
		"filepath": "incoming/movie.mkv",
		"output_filepath": "Output/",
	}
}

test_final_output_filepath_incompatible_container if {
	file.final_output_filepath == "incoming/movie.mp4" with input as {
		"filepath": "incoming/movie.avi",
		"output_filepath": "",
	}
}

test_final_output_filepath_directory_incompatible_container if {
	file.final_output_filepath == "Output/movie.mp4" with input as {
		"filepath": "incoming/movie.avi",
		"output_filepath": "Output/",
	}
}

test_final_output_filepath_custom_compatible if {
	file.final_output_filepath == "custom/path.mp4" with input as {
		"filepath": "incoming/movie.mkv",
		"output_filepath": "custom/path.mp4",
	}
}

test_final_output_filepath_custom_incompatible if {
	file.final_output_filepath == "custom/path.mp4" with input as {
		"filepath": "incoming/movie.mkv",
		"output_filepath": "custom/path.wmv",
	}
}

test_final_output_filepath_no_extension if {
	file.final_output_filepath == "" with input as {
		"filepath": "incoming/movie.mkv",
		"output_filepath": "custom/path",
	}
}

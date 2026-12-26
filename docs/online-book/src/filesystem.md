# Filesystem Work: Directories, Paths, and Line Iteration

A command-line program often needs to inspect a directory, create an output folder, move a file, or clean up a temporary result. Shelling out for these small tasks adds a dependency on external commands and platform-specific syntax. YLang 2.4.0.1 adds a small cross-platform filesystem surface through std.fs.

This chapter teaches the seven directory operations and the two string helpers that make directory listings practical to process. These functions are synchronous and report success with bool values; they do not provide a structured exception type.

## 1. Inspect before changing

Use is_file and is_dir when the program needs to distinguish a regular file from a directory:

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool file_found = fs.is_file("notes.txt");
    let bool directory_found = fs.is_dir("documents");

    print("file:", file_found);
    print("directory:", directory_found);
    return 0;
}
~~~

- fs.is_file(path: string) -> bool returns true when the path identifies a regular file.
- fs.is_dir(path: string) -> bool returns true when the path identifies a directory.

Both functions follow symbolic links where the platform supports them. A false result does not explain whether the path is missing, inaccessible, or a different kind of filesystem object. Use path.exists when you only need to know whether a path can be inspected, not whether it is a file or directory.

Relative paths are interpreted from the process working directory. Do not assume they are relative to the source file. On Windows, these APIs currently use single-byte paths, so support for non-Latin filenames can depend on the active system code page.

## 2. Create one directory level

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool created = fs.create_dir("build-output");
    if (created) {
        print("directory created");
    } else {
        print("directory was not created");
    }
    return 0;
}
~~~

fs.create_dir(path: string) -> bool attempts to create exactly one directory level. It returns true when creation succeeds. It returns false if the target already exists, the parent directory is missing, or creation otherwise fails.

It does not create missing parent directories recursively. Create parent levels one at a time and check each result.

## 3. List directory entries

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let owned_string entries = fs.list_dir(".");
    let int count = string.line_count(entries);
    print("entries:", count);
    return 0;
}
~~~

fs.list_dir(path: string) -> owned_string returns entry names separated by newline characters. It excludes the special current-directory and parent-directory entries. The operation is non-recursive: it lists the immediate contents, not every descendant.

Important behavior:

- The order is platform-dependent; do not treat it as sorted.
- An invalid or unreadable directory produces an empty string.
- A filename containing a newline cannot be represented unambiguously in this format.
- The returned value is owned. Its storage is released automatically when its owner leaves scope, unless ownership is moved.

An empty result is ambiguous: the directory may be empty, or the listing may have failed. The API does not return a separate error object for this operation.

## 4. Turn the listing into individual names

The listing is one owned string, not a general array of strings. YLang 2.4.0.1 adds two helpers for newline-delimited text:

- string.line_count(value: string) -> int counts the lines. Empty text has zero lines. A trailing newline does not create an extra final empty line.
- string.line_at(value: string, index: int) -> owned_string returns one line using a zero-based index. It preserves a carriage-return byte before LF, so CRLF input retains CR. An out-of-range index returns an empty owned string.

A valid blank line also produces an empty string. Use line_count to validate an index before calling line_at.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let owned_string entries = fs.list_dir(".");
    let int count = string.line_count(entries);
    mut index: int = 0;

    while (index < count) {
        let owned_string name = string.line_at(entries, index);
        print(name);
        index = index + 1;
    }

    return 0;
}
~~~

The loop visits indexes 0 through count - 1. Each line_at call returns a new owned string, and the local name is cleaned up at the end of its loop-body scope.

## 5. Move or rename an entry

YLang provides two names for the same move/rename operation:

- fs.move_path(source: string, destination: string) -> bool
- fs.rename(source: string, destination: string) -> bool

Both move or rename a file or directory and return true on success. They refuse a destination that already exists when the destination check is made. A move across filesystem volumes may fail.

The destination check is not an atomic no-replace guarantee. Another process could create the destination between the check and the move. Do not use this API as a concurrency-safe transaction.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool moved = fs.move_path("draft.txt", "final.txt");
    if (!moved) {
        print("move failed");
        return 1;
    }
    print("move complete");
    return 0;
}
~~~

Use rename when the operation is conceptually a rename within the same area; use move_path when the intent is to move an entry. Their documented behavior is the same.

## 6. Remove a file or empty directory

fs.remove(path: string) -> bool removes a file or an empty directory. It returns true on success and false when the operation cannot be completed.

It is deliberately not recursive. A directory containing entries cannot be removed by this function. List and remove the contents explicitly if your application needs cleanup, and be careful not to delete data the program does not own.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    let bool removed = fs.remove("temporary.txt");
    if (removed) {
        print("removed");
    } else {
        print("not removed");
    }
    return 0;
}
~~~

## 7. A complete directory workflow

The following program creates a fresh directory, writes a file, lists its entries, reads the listing one line at a time, then removes the file and the now-empty directory.

~~~ylang
import std.fs;
import std.string;

fn int main() {
    if (!fs.create_dir("ylang-fs-demo")) {
        print("create failed");
        return 1;
    }

    if (!fs.write_text("ylang-fs-demo/note.txt", "first line\nsecond line")) {
        print("write failed");
        return 1;
    }

    let owned_string entries = fs.list_dir("ylang-fs-demo");
    let int count = string.line_count(entries);
    mut index: int = 0;

    while (index < count) {
        let owned_string name = string.line_at(entries, index);
        print(name);
        index = index + 1;
    }

    if (!fs.remove("ylang-fs-demo/note.txt")) {
        print("file cleanup failed");
        return 1;
    }
    if (!fs.remove("ylang-fs-demo")) {
        print("directory cleanup failed");
        return 1;
    }

    return 0;
}
~~~

Expected output on a fresh run:

~~~text
note.txt
~~~

The example assumes the demo directory does not already exist. If a previous run stopped before cleanup, inspect and clean that directory before running the example again.

## One integrated exercise: safe output-folder manager

Write output_manager.yl.

Requirements:

1. Check whether a directory named reports exists with fs.is_dir.
2. If it does not exist, create it with fs.create_dir and handle a false result.
3. Write a text file named summary.txt inside it using fs.write_text.
4. Use fs.list_dir and string.line_count to determine how many entries are present.
5. Print each entry using a zero-based loop and string.line_at.
6. Confirm the file with fs.is_file.
7. Remove the file, then remove the empty reports directory. Check every bool result.

Acceptance criteria:

- The program never assumes create_dir succeeded without checking.
- It does not attempt to remove the directory before removing its file.
- It uses line_count as the loop bound and indexes from zero.
- It does not assume directory listing order.
- It leaves no reports directory behind after a successful run.

## Summary

- is_file and is_dir distinguish regular files and directories; both follow symbolic links where supported.
- create_dir creates one level only.
- list_dir returns an owned, non-recursive, newline-separated listing with platform-dependent order.
- line_count and line_at provide zero-based access to newline-delimited text; CR before LF is preserved.
- move_path and rename move entries but may fail across volumes and are not atomic no-replace operations.
- remove deletes files or empty directories only; it never recursively deletes a tree.

For the complete API and platform contract, see the [language specification](reference/language-spec.md) and [2.4.0.1 maintenance notes](reference/CHANGELOG-2.4.0.1.md).

import gleam/list
import gleam/string
import simplifile

pub fn write_file(path: String, content: String) -> Nil {
  let directory = case string.split(path, "/") |> list.reverse {
    [_, ..parents] -> list.reverse(parents) |> string.join("/")
    [] -> ""
  }
  let assert Ok(_) = case directory {
    "" -> Ok(Nil)
    directory -> simplifile.create_directory_all(directory)
  }
  let assert Ok(_) = simplifile.write(path, content)
  Nil
}

@external(erlang, "erlang", "halt")
pub fn halt(status: Int) -> Nil

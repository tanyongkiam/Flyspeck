(* Writes the certificates of binary/ as text, in text/, for Candle, which
   cannot read OCaml's Marshal format. In formal_lp/glpk, with OCaml 4.14 or
   later (writes about 250 MB; needs tar):

     ocaml certificates_to_text.ml [FILE...]

   A FILE is a name in binary/, such as easy_1.dat; the default is all.

   A text file has the number of certificates, then for each one the line
   "H " and its hypermap string, and its case. A case is
     T precision infeasible n1 n2 n3
   and the n1 constraints, n2 target variables and n3 variable bounds, one a
   line, as name|indices|coefficients; or
     S split_type n face
   and its n cases. Lp_certificate.read_text_lp_certificates reads it. *)

(* The types of formal_lp/hypermap/main/lp_certificate.hl *)
type constraint_type = string * int list * int64 list
type terminal_case = {
  precision : int;
  infeasible : bool;
  constraints : constraint_type list;
  target_variables : constraint_type list;
  variable_bounds : constraint_type list;
}
type split_case = { split_type : string; split_face : int list }
type lp_certificate_case =
    Lp_terminal of terminal_case
  | Lp_split of split_case * lp_certificate_case list
type lp_certificate = { hypermap_string : string; root_case : lp_certificate_case }

let read_certificates file : lp_certificate list =
  let ic = open_in_bin file in
  Fun.protect ~finally:(fun () -> close_in ic) (fun () -> Marshal.from_channel ic)

(* s, checked to have none of the characters that separate fields *)
let field separators s =
  if String.exists (fun c -> c = '\n' || String.contains separators c) s
  then failwith ("separator in " ^ s) else s

let ints l = String.concat " " (List.map string_of_int l)

let write_certificates file certificates =
  let oc = open_out_bin file in
  let line s = output_string oc s; output_char oc '\n' in
  let write_constraint (name, indices, coefficients) =
    line (String.concat "|"
      [field "|" name; ints indices;
       String.concat " " (List.map Int64.to_string coefficients)]) in
  let rec write_case = function
    | Lp_terminal t ->
        let ls = [t.constraints; t.target_variables; t.variable_bounds] in
        line ("T " ^ ints (t.precision :: Bool.to_int t.infeasible :: List.map List.length ls));
        List.iter (List.iter write_constraint) ls
    | Lp_split (s, cases) ->
        line (String.concat " "
          ("S" :: field " " s.split_type :: List.map string_of_int (List.length cases :: s.split_face)));
        List.iter write_case cases in
  line (string_of_int (List.length certificates));
  List.iter (fun c -> line ("H " ^ field "" c.hypermap_string); write_case c.root_case) certificates;
  close_out oc

let run command = if Sys.command command <> 0 then failwith command

let convert name =
  let binary = Filename.concat "binary" name in
  let text base = Filename.concat "text" (base ^ ".txt") in
  if Filename.check_suffix name ".dat" then
    write_certificates (text (Filename.chop_suffix name ".dat")) (read_certificates binary)
  else if Filename.check_suffix name ".tar.gz" then begin
    let base = Filename.chop_suffix name ".tar.gz" in
    let dir = Filename.temp_file base "" in
    Sys.remove dir;
    Sys.mkdir dir 0o700;
    run (Filename.quote_command "tar" ["-xzf"; binary; "-C"; dir]);
    let files = List.map (Filename.concat dir) (List.sort compare (Array.to_list (Sys.readdir dir))) in
    write_certificates (text base) (List.concat_map read_certificates files);
    List.iter Sys.remove files;
    Sys.rmdir dir
  end
  else failwith (name ^ ": neither .dat nor .tar.gz")

let () =
  if not (Sys.file_exists "text") then Sys.mkdir "text" 0o755;
  let names = match List.tl (Array.to_list Sys.argv) with
    | [] -> List.sort compare (Array.to_list (Sys.readdir "binary"))
    | names -> names in
  List.iter (fun name -> print_endline name; convert name) names

# Telescope and existing vimrc calls use Vim's per-kind autoload names.
let
  autoload = kind: {
    name = "autoload/mr/${kind}.vim";
    value = ''
      function! mr#${kind}#list() abort
        return v:lua.require'config.mr'.list('${kind}')
      endfunction
      function! mr#${kind}#delete(path) abort
        call v:lua.require'config.mr'.delete('${kind}', a:path)
      endfunction
      function! mr#${kind}#start_recording() abort
        call v:lua.require'config.mr'.set_recording('${kind}', v:true)
      endfunction
      function! mr#${kind}#stop_recording() abort
        call v:lua.require'config.mr'.set_recording('${kind}', v:false)
      endfunction
    '';
  };
in
{
  "lua/config/mr.lua" = builtins.readFile ./mr.lua;
  "autoload/mr.vim" = ''
    function! mr#filter(items, path) abort
      let dir = simplify(v:lua.require'config.mr'.absolute(a:path) .. '/')
      return filter(a:items, {_, path -> stridx(path, dir) == 0})
    endfunction

    " Vim Funcrefs do not survive a round trip through vim.g.
    function! mr#accept(kind, path) abort
      for Predicate in g:mr#{a:kind}#predicates
        if !Predicate(a:path)
          return 0
        endif
      endfor
      return 1
    endfunction
  '';
}
// builtins.listToAttrs (
  map autoload [
    "mru"
    "mrw"
    "mrr"
    "mrd"
  ]
)

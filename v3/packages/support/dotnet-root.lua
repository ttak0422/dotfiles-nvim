-- Look for both solution formats at each level. Prioritizing all .sln
-- files over .slnx can attach C# to an unrelated parent workspace.
return function(project_root)
  return function(buf, on_dir)
    local root = vim.fs.root(buf, function(name)
      return name:match("%.slnx?$")
    end)
    if root then
      return on_dir(root)
    end
    -- Keep each server's own fallback for standalone projects and scripts.
    return project_root(buf, on_dir)
  end
end

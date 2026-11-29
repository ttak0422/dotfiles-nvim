return function(prompt_actions)
  return function(projects, on_choice)
    local actions = require("telescope.actions")
    local by_id = {}
    for _, project in ipairs(projects) do
      by_id[project.project_id] = project
    end

    local function open(buf, project)
      actions.close(buf)
      on_choice(project)
    end
    local pick = prompt_actions.with_mapping(function(opts)
      require("telescope.pickers").new(opts, {
        finder = require("telescope.finders").new_table({
          results = projects,
          entry_maker = function(project)
            local label = project.title .. " (" .. project.project_id .. ")"
            return { value = project, ordinal = label, display = label }
          end,
        }),
        sorter = require("telescope.config").values.generic_sorter(opts),
      }):find()
    end, function(buf, prompt)
      local id = vim.trim(prompt)
      local project = by_id[id]
      if project then
        open(buf, project)
      else
        vim.notify("No timeline project with ID: " .. id, vim.log.levels.WARN)
      end
    end)

    pick({
      prompt_title = "Sidebar timeline | <C-o> exact ID",
      attach_mappings = function(buf)
        actions.select_default:replace(function()
          local entry = require("telescope.actions.state").get_selected_entry()
          if entry then open(buf, entry.value) end
        end)
        return true
      end,
    })
  end
end

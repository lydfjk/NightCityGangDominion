local M = {}
local separator = package.config:sub(1, 1)

local function run(command)
    local status = os.execute(command)
    assert(status == true or status == 0, "test directory command failed: " .. command)
end

function M.create()
    local marker = os.tmpname()
    if separator ~= "\\" then
        os.remove(marker)
    end
    local name = assert(marker:match("([^/\\]+)$")):gsub("[^A-Za-z0-9_-]", "_")
    local root = "tests" .. separator .. ".ngd-test-" .. name
    run('mkdir "' .. root .. '"')
    return root
end

function M.remove(root, ...)
    for i = 1, select("#", ...) do
        local campaign = select(i, ...)
        for _, slot in ipairs({"a", "b"}) do
            os.remove(root .. "/ngd_lab_" .. campaign .. "." .. slot .. ".dat")
        end
    end
    run('rmdir "' .. root .. '"')
end

return M

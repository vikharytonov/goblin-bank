-- Zero-dependency Lua 5.1 test runner for GoblinBank.

local T = {}
local suites = {}
local currentSuite = nil

local function formatValue(v)
  if type(v) == "string" then
    return string.format("%q", v)
  end
  return tostring(v)
end

local function isNaN(v)
  return v ~= v
end

local function valuesEqual(a, b)
  if a == b then
    return true
  end
  return isNaN(a) and isNaN(b)
end

local function deepEqual(actual, expected, path, visited)
  if valuesEqual(actual, expected) then
    return true, nil
  end
  if type(actual) ~= type(expected) then
    return false, string.format(
      "type mismatch at %s: expected %s (%s), got %s (%s)",
      path, type(expected), formatValue(expected), type(actual), formatValue(actual)
    )
  end
  if type(actual) ~= "table" then
    return false, string.format(
      "value mismatch at %s: expected %s, got %s",
      path, formatValue(expected), formatValue(actual)
    )
  end

  visited = visited or {}
  if visited[actual] and visited[actual][expected] then
    return true, nil
  end
  visited[actual] = visited[actual] or {}
  visited[actual][expected] = true

  local seen = {}
  for k, ev in pairs(expected) do
    seen[k] = true
    local keyPath = path .. "[" .. formatValue(k) .. "]"
    local ok, err = deepEqual(actual[k], ev, keyPath, visited)
    if not ok then
      return false, err
    end
  end
  for k, av in pairs(actual) do
    if not seen[k] then
      local keyPath = path .. "[" .. formatValue(k) .. "]"
      return false, string.format(
        "unexpected key at %s: got %s",
        keyPath, formatValue(av)
      )
    end
  end
  return true, nil
end

function T.describe(name, fn)
  local prevSuite = currentSuite
  currentSuite = name
  local ok, err = pcall(fn)
  currentSuite = prevSuite
  if not ok then
    error(err, 0)
  end
end

function T.test(name, fn)
  local fullName = currentSuite and (currentSuite .. " :: " .. name) or name
  suites[#suites + 1] = { name = fullName, fn = fn }
end

function T.assertTrue(value, msg)
  if not value then
    error((msg and (msg .. ": ") or "") .. "expected truthy value, got " .. formatValue(value), 2)
  end
end

function T.assertFalse(value, msg)
  if value then
    error((msg and (msg .. ": ") or "") .. "expected falsy value, got " .. formatValue(value), 2)
  end
end

function T.assertNil(value, msg)
  if value ~= nil then
    error((msg and (msg .. ": ") or "") .. "expected nil, got " .. formatValue(value), 2)
  end
end

function T.assertNotNil(value, msg)
  if value == nil then
    error((msg and (msg .. ": ") or "") .. "expected non-nil value, got nil", 2)
  end
end

function T.assertEqual(actual, expected, msg)
  if not valuesEqual(actual, expected) then
    error(
      (msg and (msg .. ": ") or "")
        .. "expected " .. formatValue(expected)
        .. ", got " .. formatValue(actual),
      2
    )
  end
end

function T.assertNotEqual(actual, expected, msg)
  if valuesEqual(actual, expected) then
    error(
      (msg and (msg .. ": ") or "")
        .. "expected value different from " .. formatValue(expected),
      2
    )
  end
end

function T.assertTableEqual(actual, expected, msg)
  local ok, diff = deepEqual(actual, expected, "root")
  if not ok then
    error((msg and (msg .. ": ") or "") .. diff, 2)
  end
end

function T.assertThrows(fn, expectedPattern, msg)
  if type(fn) ~= "function" then
    error(
      (msg and (msg .. ": ") or "")
        .. "assertThrows requires a function, got " .. type(fn),
      2
    )
  end
  local ok, err = pcall(fn)
  if ok then
    error((msg and (msg .. ": ") or "") .. "expected function to throw, but it succeeded", 2)
  end
  if expectedPattern and not string.find(tostring(err), expectedPattern) then
    error(
      (msg and (msg .. ": ") or "")
        .. "error " .. formatValue(tostring(err))
        .. " did not match pattern " .. formatValue(expectedPattern),
      2
    )
  end
  return err
end

function T.loadModule(path, ns)
  local addonNS = ns or {}
  local chunk, loadErr = loadfile(path)
  if not chunk then
    error("failed to load module " .. path .. ": " .. tostring(loadErr), 2)
  end
  chunk("GoblinBank", addonNS)
  return addonNS
end

local function discoverTestFiles()
  local files = {}
  local handle = io.popen('find tests -maxdepth 1 -type f -name "test_*.lua" | sort')
  if not handle then
    error("failed to discover test files")
  end
  for line in handle:lines() do
    if line ~= "" then
      files[#files + 1] = line
    end
  end
  handle:close()
  return files
end

local function main(cliArgs)
  local files = {}
  if cliArgs and #cliArgs > 0 then
    for i = 1, #cliArgs do
      files[#files + 1] = cliArgs[i]
    end
  else
    files = discoverTestFiles()
  end

  if #files == 0 then
    io.stderr:write("No test files found.\n")
    os.exit(1)
  end

  local loadFailures = 0
  for i = 1, #files do
    local filePath = files[i]
    local chunk, loadErr = loadfile(filePath)
    if not chunk then
      io.stderr:write("LOAD FAIL " .. filePath .. ": " .. tostring(loadErr) .. "\n")
      loadFailures = loadFailures + 1
    else
      local ok, runErr = xpcall(function()
        chunk(T)
      end, debug.traceback)
      if not ok then
        io.stderr:write("LOAD FAIL " .. filePath .. ":\n" .. tostring(runErr) .. "\n")
        loadFailures = loadFailures + 1
      end
    end
  end

  local passed = 0
  local failed = loadFailures

  for i = 1, #suites do
    local tc = suites[i]
    local ok, err = xpcall(tc.fn, debug.traceback)
    if ok then
      passed = passed + 1
      print("PASS " .. tc.name)
    else
      failed = failed + 1
      io.stderr:write("FAIL " .. tc.name .. "\n" .. tostring(err) .. "\n")
    end
  end

  print(string.format("\nSummary: %d passed, %d failed, %d total", passed, failed, passed + failed))
  if failed > 0 or (passed + failed) == 0 then
    os.exit(1)
  end
  os.exit(0)
end

main(arg)

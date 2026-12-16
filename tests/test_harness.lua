local T = ...

T.describe("Test Harness Assertions", function()
  T.test("assertEqual passes for matching primitives and fails on mismatch", function()
    T.assertEqual(42, 42)
    T.assertEqual("gold", "gold")
    T.assertThrows(function()
      T.assertEqual(1, 2)
    end, "expected 2, got 1")
  end)

  T.test("assertTableEqual compares nested tables and reports path mismatches", function()
    T.assertTableEqual({ a = 1, b = { c = "x" } }, { a = 1, b = { c = "x" } })
    T.assertThrows(function()
      T.assertTableEqual({ a = 1, b = { c = "y" } }, { a = 1, b = { c = "x" } })
    end, 'value mismatch at root%["b"%]%["c"%]')
    T.assertThrows(function()
      T.assertTableEqual({ a = 1, extra = true }, { a = 1 })
    end, 'unexpected key at root%["extra"%]')
  end)

  T.test("assertThrows verifies error throwing and pattern matching", function()
    T.assertThrows(function()
      error("copper delta must be non-zero")
    end, "non%-zero")
    T.assertThrows(function()
      T.assertThrows(function()
        return true
      end)
    end, "expected function to throw")
  end)

  T.test("boolean and nil assertions behave as expected", function()
    T.assertTrue(true)
    T.assertFalse(false)
    T.assertNil(nil)
    T.assertNotNil(0)
    T.assertNotEqual(1, 2)
  end)

  T.test("handles NaN explicitly in assertEqual, assertNotEqual, and assertTableEqual", function()
    local nan = 0 / 0
    T.assertEqual(nan, 0 / 0)
    T.assertTableEqual({ v = nan }, { v = 0 / 0 })
    T.assertThrows(function()
      T.assertNotEqual(nan, 0 / 0)
    end, "expected value different")
  end)

  T.test("assertTableEqual handles cyclic tables without stack overflow", function()
    local a = { x = 1 }
    a.self = a
    local b = { x = 1 }
    b.self = b
    T.assertTableEqual(a, b)

    local c = { x = 2 }
    c.self = c
    T.assertThrows(function()
      T.assertTableEqual(a, c)
    end, 'value mismatch at root%["x"%]')
  end)

  T.test("assertThrows rejects non-function arguments", function()
    T.assertThrows(function()
      T.assertThrows(nil)
    end, "assertThrows requires a function")
  end)

  T.test("describe restores suite name when callback throws", function()
    local ok = pcall(function()
      T.describe("BrokenSuite", function()
        error("boom")
      end)
    end)
    T.assertFalse(ok)
    local ran = false
    T.describe("NextSuite", function()
      ran = true
    end)
    T.assertTrue(ran)
  end)

  T.test("loadModule loads Lua chunks with addon name and shared namespace", function()
    local tmpPath = os.tmpname()
    local f = assert(io.open(tmpPath, "w"))
    f:write("local addonName, NS = ...\nNS.loadedFrom = addonName\n")
    f:close()
    local ok, nsOrErr = pcall(T.loadModule, tmpPath, { existing = true })
    os.remove(tmpPath)
    T.assertTrue(ok, tostring(nsOrErr))
    T.assertEqual(nsOrErr.loadedFrom, "GoblinBank")
    T.assertTrue(nsOrErr.existing)
  end)
end)

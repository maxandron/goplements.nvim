---@module 'luassert'

local goplements = require("goplements")

describe("set_virt_text", function()
  it("should not set text if the names array is empty", function()
    local namespace = vim.api.nvim_create_namespace("test")
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "package main" })

    goplements.set_virt_text(namespace, buf, 0, "prefix", {})

    local extmarks = vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, {})
    assert.are.same({}, extmarks)
  end)

  it("concatenates prefix and names", function()
    local namespace = vim.api.nvim_create_namespace("test")
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "package main" })

    goplements.set_virt_text(namespace, buf, 0, "prefix ", { "name1", "name2" })

    local extmarks = vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, { details = true })
    assert.are_same(1, #extmarks)
    assert.are.same("prefix name1, name2", extmarks[1][4].virt_text[1][1])
  end)

  it("updates existing extmark", function()
    local namespace = vim.api.nvim_create_namespace("test")
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "package main" })

    goplements.set_virt_text(namespace, buf, 0, "prefix ", { "name1", "name2" })
    goplements.set_virt_text(namespace, buf, 0, "prefix ", { "name3", "name4" })

    local extmarks = vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, { details = true })
    assert.are_same(1, #extmarks)
    assert.are.same("prefix name3, name4", extmarks[1][4].virt_text[1][1])
  end)

  it("ignores deleted buffers without error", function()
    local namespace = vim.api.nvim_create_namespace("test")
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "package main" })
    vim.api.nvim_buf_delete(buf, { force = true })

    assert.has_no.errors(function()
      goplements.set_virt_text(namespace, buf, 0, "prefix ", { "name1" })
    end)
  end)

  it("ignores unloaded buffers without error", function()
    local namespace = vim.api.nvim_create_namespace("test")
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "package main", "type Foo struct{}" })
    vim.cmd("bunload! " .. buf)

    assert.is_true(vim.api.nvim_buf_is_valid(buf))
    assert.is_false(vim.api.nvim_buf_is_loaded(buf))
    assert.has_no.errors(function()
      goplements.set_virt_text(namespace, buf, 0, "prefix ", { "name1" })
      goplements.set_virt_text(namespace, buf, 1, "prefix ", { "name1" })
    end)

    local extmarks = vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, {})
    assert.are.same({}, extmarks)

    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  it("ignores out-of-range and negative lines without error", function()
    local namespace = vim.api.nvim_create_namespace("test")
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "package main" })

    assert.has_no.errors(function()
      goplements.set_virt_text(namespace, buf, -1, "prefix ", { "name1" })
      goplements.set_virt_text(namespace, buf, 1, "prefix ", { "name1" })
      goplements.set_virt_text(namespace, buf, 10, "prefix ", { "name1" })
    end)

    local extmarks = vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, {})
    assert.are.same({}, extmarks)

    vim.api.nvim_buf_delete(buf, { force = true })
  end)
end)

describe("get_package_name", function()
  it("can find the package name", function()
    local package = goplements.get_package_name({
      "// not a package name",
      "",
      "// Also not a package",
      "a mistaken package name",
      "package bad name",
      "package main",
      "package notmain",
    })

    assert.are.same("main", package)
  end)
end)

describe("implementation_callback", function()
  before_each(function()
    goplements.config.display_package = false
  end)

  local stub = require("luassert.stub")

  it("always publishes names", function()
    local called = false
    goplements.implementation_callback({}, {}, function(names)
      called = true
      assert.are.same({}, names)
    end)
    assert.is_true(called)
  end)

  it("retrieves the names from files", function()
    goplements.config.display_package = false

    local fn = stub.new(vim.fn, "readfile")
    fn.returns({ "package foo", "func main() {}" })

    goplements.implementation_callback({}, {
      {
        uri = "file://uri",
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 9 } },
      },
      {
        uri = "file://uri2",
        range = { start = { line = 0, character = 8 }, ["end"] = { line = 1, character = 11 } },
      },
    }, function(names)
      assert.are.same({ "main", "foo" }, names)
    end)

    assert.is_true(fn:called_with({ "/uri", n = 1 }))
    assert.is_true(fn:called_with({ "/uri2", n = 1 }))

    fn:revert()
  end)

  it("retrieves the package name from the file", function()
    goplements.config.display_package = true

    local fn = stub.new(vim.fn, "readfile")
    fn.returns({ "package foo", "func main() {}" })

    goplements.implementation_callback({}, {
      {
        uri = "file://uri",
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 9 } },
      },
    }, function(names)
      assert.are.same({ "foo.main" }, names)
    end)

    assert.is_true(fn:called_with({ "/uri", n = 1 }))

    fn:revert()
  end)

  it("doesn't read the same file twice", function()
    goplements.config.display_package = true
    local fn = stub.new(vim.fn, "readfile")
    local data = { "package foo", "func main() {}" }
    fn.returns(data)

    local cache = {}
    goplements.implementation_callback(cache, {
      {
        uri = "file://uri",
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 9 } },
      },
      {
        uri = "file://uri",
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 9 } },
      },
    }, function(names)
      assert.are.same({ "foo.main", "foo.main" }, names)
    end)

    assert.is_true(fn:called(1))

    assert.are.same(cache["/uri"], data)

    fn:revert()
  end)

  it("read lines from current buffer not filesystem", function()
    goplements.config.display_package = true
    local fn = stub.new(vim.fn, "readfile")
    local data = { "package foo", "func main() {}" }
    fn.returns(data)

    local cache = {}
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, "/uri")
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, data)
    vim.api.nvim_set_current_buf(buf)

    goplements.implementation_callback(cache, {
      {
        uri = "file://uri",
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 9 } },
      },
    }, function(names)
      assert.are.same({ "foo.main" }, names)
    end)

    assert.is_false(fn:called(), "readfile should not be called")

    assert.is_nil(cache["/uri"])

    vim.api.nvim_buf_delete(buf, { force = true })
    fn:revert()
  end)

  it("read lines from another buffer if loaded", function()
    local fn = stub.new(vim.fn, "readfile")
    fn.returns({ "package bad", "func soup() {}" })

    local data1 = { "package foo", "func main() {}" }
    local data2 = { "package bar", "func coop() {}" }

    local cache = {}
    local buf1 = vim.api.nvim_create_buf(false, true)
    local buf2 = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf1, "/uri")
    vim.api.nvim_buf_set_name(buf2, "/uri2")
    vim.api.nvim_buf_set_lines(buf1, 0, -1, false, data1)
    vim.api.nvim_buf_set_lines(buf2, 0, -1, false, data2)

    goplements.implementation_callback(cache, {
      {
        uri = "file://uri",
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 9 } },
      },
      {
        uri = "file://uri2",
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 9 } },
      },
    }, function(names)
      assert.are.same({ "main", "coop" }, names)
    end)

    assert.is_false(fn:called(), "readfile should not be called")

    assert.is_nil(cache["/uri"])
    vim.api.nvim_buf_delete(buf1, { force = true })
    vim.api.nvim_buf_delete(buf2, { force = true })
  end)
end)

describe("find_types", function()
  it("should find all structs and interfaces", function()
    local fdata = {
      "package main",
      "type MyStruct struct {",
      "  Field1 string",
      "}",
      "type MyStruct2 struct{   ",
      "  Field1 string",
      "}",
      "type My3struct struct {",
      "  Field1 string",
      "}",
      "type  MyInterface interface {",
      "  Method1()",
      "}",
      "type Myinterface interface {",
      "  Method1()",
      "}",
    }

    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, fdata)

    local assert_types = function(types)
      assert.are.same(#types, 5)
      assert.are.same(types[1], { line = 1, character = 5, type = "struct" })
      assert.are.same(types[2], { line = 4, character = 5, type = "struct" })
      assert.are.same(types[3], { line = 7, character = 5, type = "struct" })
      assert.are.same(types[4], { line = 10, character = 6, type = "interface" })
      assert.are.same(types[5], { line = 13, character = 5, type = "interface" })
    end

    local pattern_types = goplements.find_types_patterns(buf)
    assert_types(pattern_types)

    local parser = vim.treesitter.get_parser(buf, "go")
    local ts_types = goplements.find_types_ts(parser)
    assert_types(ts_types)

    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  it("passes explicit bufnr to query:iter_captures instead of current buffer 0", function()
    local stub = require("luassert.stub")
    local buf_target = vim.api.nvim_create_buf(false, true)
    local buf_other = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(buf_other)

    local captured_sources = {}
    local query_parse = stub.new(vim.treesitter.query, "parse")
    query_parse.returns({
      captures = {},
      iter_captures = function(_, _, source)
        table.insert(captured_sources, source)
        return function()
          return nil
        end
      end,
    })

    local fake_parser = {
      parse = function()
        return {
          {
            root = function()
              return {}
            end,
          },
        }
      end,
      source = function()
        return buf_target
      end,
    }

    local get_parser = stub.new(vim.treesitter, "get_parser")
    get_parser.returns(fake_parser)

    local ok_find, err_find = pcall(function()
      goplements.find_types(buf_target)
      goplements.find_types_ts(fake_parser)
      goplements.find_types_ts({ parse = fake_parser.parse })
    end)

    get_parser:revert()
    query_parse:revert()
    vim.api.nvim_buf_delete(buf_target, { force = true })
    vim.api.nvim_buf_delete(buf_other, { force = true })

    assert.is_true(ok_find, tostring(err_find))
    assert.are.same({ buf_target, buf_target, 0 }, captured_sources)
  end)
end)

local function create_mock_client()
  local requests = {}
  local client = {
    request = function(a, b, c, d, e)
      if vim.fn.has("nvim-0.11") == 1 then
        table.insert(requests, { method = b, params = c, callback = d, bufnr = e })
      else
        table.insert(requests, { method = a, params = b, callback = c, bufnr = d })
      end
    end,
  }
  return client, requests
end

describe("get_implementation_names", function()
  it("passes explicit bufnr to make_text_document_params and client request", function()
    local buf_target = vim.api.nvim_create_buf(false, true)
    local buf_other = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf_target, "/target.go")
    vim.api.nvim_buf_set_name(buf_other, "/other.go")
    vim.api.nvim_set_current_buf(buf_other)

    local client, requests = create_mock_client()
    goplements.get_implementation_names({}, client, 1, 5, function() end, buf_target)

    assert.are.same(1, #requests)
    assert.are.same("textDocument/implementation", requests[1].method)
    assert.are.same(vim.uri_from_bufnr(buf_target), requests[1].params.textDocument.uri)
    assert.are.same(buf_target, requests[1].bufnr)

    vim.api.nvim_buf_delete(buf_target, { force = true })
    vim.api.nvim_buf_delete(buf_other, { force = true })
  end)
end)

describe("annotate_structs_interfaces", function()
  local stub = require("luassert.stub")

  local function setup_go_buffers()
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, "/iface.go")
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "package main",
      "type MyInterface interface {",
      "  Do()",
      "}",
    })

    local impl_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(impl_buf, "/impl.go")
    vim.api.nvim_buf_set_lines(impl_buf, 0, -1, false, {
      "package main",
      "type MyStruct struct{}",
    })

    local lsp_result = {
      {
        uri = vim.uri_from_bufnr(impl_buf),
        range = { start = { line = 1, character = 5 }, ["end"] = { line = 1, character = 13 } },
      },
    }

    return buf, impl_buf, lsp_result
  end

  before_each(function()
    goplements._enabled = true
    goplements.config.display_package = false
  end)

  it("applies virtual text when buffer changedtick is unchanged", function()
    local namespace = vim.api.nvim_create_namespace("test_annotate_fresh")
    local buf, impl_buf, lsp_result = setup_go_buffers()
    local client, requests = create_mock_client()
    local get_clients = stub.new(vim.lsp, "get_clients")
    get_clients.returns({ client })

    local ok, err = pcall(function()
      goplements:annotate_structs_interfaces(namespace, buf)
      assert.are.same(1, #requests)
      requests[1].callback(nil, lsp_result)
    end)

    get_clients:revert()
    local extmarks = vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, { details = true })
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.api.nvim_buf_delete(impl_buf, { force = true })

    assert.is_true(ok, tostring(err))
    assert.are.same(1, #extmarks)
    assert.are.same("implemented by: MyStruct", extmarks[1][4].virt_text[1][1])
  end)

  it("drops stale LSP results after buffer edits change changedtick", function()
    local namespace = vim.api.nvim_create_namespace("test_annotate_stale_edit")
    local buf, impl_buf, lsp_result = setup_go_buffers()
    local client, requests = create_mock_client()
    local get_clients = stub.new(vim.lsp, "get_clients")
    get_clients.returns({ client })

    local ok, err = pcall(function()
      goplements:annotate_structs_interfaces(namespace, buf)
      assert.are.same(1, #requests)
      vim.api.nvim_buf_set_lines(buf, 0, 0, false, { "// edited" })
      requests[1].callback(nil, lsp_result)
    end)

    get_clients:revert()
    local extmarks = vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, {})
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.api.nvim_buf_delete(impl_buf, { force = true })

    assert.is_true(ok, tostring(err))
    assert.are.same({}, extmarks)
  end)

  it("drops stale LSP results after buffer is unloaded without error", function()
    local namespace = vim.api.nvim_create_namespace("test_annotate_stale_unload")
    local buf, impl_buf, lsp_result = setup_go_buffers()
    local client, requests = create_mock_client()
    local get_clients = stub.new(vim.lsp, "get_clients")
    get_clients.returns({ client })

    local ok, err = pcall(function()
      goplements:annotate_structs_interfaces(namespace, buf)
      assert.are.same(1, #requests)
      vim.cmd("bunload! " .. buf)
      assert.is_false(vim.api.nvim_buf_is_loaded(buf))
      requests[1].callback(nil, lsp_result)
    end)

    get_clients:revert()
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.api.nvim_buf_delete(impl_buf, { force = true })

    assert.is_true(ok, tostring(err))
  end)

  it("drops stale LSP results after buffer is deleted without error", function()
    local namespace = vim.api.nvim_create_namespace("test_annotate_stale_delete")
    local buf, impl_buf, lsp_result = setup_go_buffers()
    local client, requests = create_mock_client()
    local get_clients = stub.new(vim.lsp, "get_clients")
    get_clients.returns({ client })

    local ok, err = pcall(function()
      goplements:annotate_structs_interfaces(namespace, buf)
      assert.are.same(1, #requests)
      vim.api.nvim_buf_delete(buf, { force = true })
      assert.is_false(vim.api.nvim_buf_is_valid(buf))
      requests[1].callback(nil, lsp_result)
    end)

    get_clients:revert()
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    vim.api.nvim_buf_delete(impl_buf, { force = true })

    assert.is_true(ok, tostring(err))
  end)
end)

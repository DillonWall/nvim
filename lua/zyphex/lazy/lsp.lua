return {

    {
        "nvimtools/none-ls.nvim",
        event = { "BufReadPre", "BufNewFile" },
        dependencies = { "nvim-lua/plenary.nvim" },
    },

    {
        "neovim/nvim-lspconfig",
        dependencies = {
            "williamboman/mason.nvim",
            "williamboman/mason-lspconfig.nvim",
            "hrsh7th/cmp-nvim-lsp",
            "hrsh7th/cmp-buffer",
            "hrsh7th/cmp-path",
            "hrsh7th/cmp-cmdline",
            "hrsh7th/nvim-cmp",
            "L3MON4D3/LuaSnip",
            "saadparwaiz1/cmp_luasnip",
            "j-hui/fidget.nvim",
            "nvimtools/none-ls.nvim",
        },

        config = function()
            local cmp = require('cmp')
            local cmp_lsp = require("cmp_nvim_lsp")
            local capabilities = vim.tbl_deep_extend(
                "force",
                {},
                vim.lsp.protocol.make_client_capabilities(),
                cmp_lsp.default_capabilities())

            require("fidget").setup({})
            require("mason").setup()
            vim.lsp.config('zls', {
                capabilities = capabilities,
                settings = {
                    zls = {
                        enable_snippets = true,
                        warn_style = true,
                        -- Run `zig build` on every save; compile errors arrive as diagnostics.
                        enable_build_on_save = true,
                        build_on_save_args = { "install" },
                    },
                },
                on_attach = function(_, bufnr)
                    vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
                end,
            })

            -- ZLS only decides which module a file belongs to when the file is opened.
            -- When a save changes a file's @import lines, reopen the other Zig buffers
            -- in ZLS so newly imported files pick up the module's imports (e.g. raylib).
            local zig_imports = {}
            local function import_lines(buf)
                local found = {}
                for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
                    if line:find('@import', 1, true) then table.insert(found, line) end
                end
                return table.concat(found, '\n')
            end
            vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufWritePost' }, {
                pattern = '*.zig',
                callback = function(ev)
                    local imports = import_lines(ev.buf)
                    local changed = ev.event == 'BufWritePost' and zig_imports[ev.buf] ~= imports
                    zig_imports[ev.buf] = imports
                    if not changed then return end
                    for _, client in ipairs(vim.lsp.get_clients({ name = 'zls' })) do
                        local others = vim.tbl_filter(function(buf) return buf ~= ev.buf end,
                            vim.tbl_keys(client.attached_buffers))
                        for _, buf in ipairs(others) do
                            vim.lsp.buf_detach_client(buf, client.id)
                            vim.lsp.buf_attach_client(buf, client.id)
                        end
                    end
                end,
            })

            require("mason-lspconfig").setup({
                ensure_installed = {
                    "lua_ls",
                    -- "gopls",
                    "html",
                    "cssls",
                    "tailwindcss",
                    "emmet_language_server",
                    "eslint",
                    "ts_ls",
                    -- "gopls@v0.14.2",
                    "basedpyright",
                    "zls",
                },
                handlers = {
                    function(server_name) -- default handler (optional)
                        require("lspconfig")[server_name].setup {
                            capabilities = capabilities
                        }
                    end,

                    ["lua_ls"] = function()
                        local lspconfig = require("lspconfig")
                        lspconfig.lua_ls.setup {
                            capabilities = capabilities,
                            settings = {
                                Lua = {
                                    runtime = { version = "Lua 5.1" },
                                    diagnostics = {
                                        globals = { "bit", "vim", "it", "describe", "before_each", "after_each" },
                                    }
                                }
                            }
                        }
                    end,
                    ['ts_ls'] = function()
                        -- 1. Import Mason Registry
                        -- local mason_registry = require('mason-registry')
                        -- local vue_language_server_path = mason_registry.get_package('vue-language-server'):get_install_path() ..
                        --     '/node_modules/@vue/language-server'

                        -- 2. Import lspconfig
                        local lspconfig = require('lspconfig')

                        -- 3. Configure ts_ls for TypeScript and Vue
                        lspconfig.ts_ls.setup {
                            -- init_options = {
                            --     plugins = {
                            --         {
                            --             name = '@vue/typescript-plugin',
                            --             location = vue_language_server_path,
                            --             languages = { 'vue' },
                            --         },
                            --     },
                            -- },
                            filetypes = { 'typescript', 'javascript', 'javascriptreact', 'typescriptreact', 'vue' },
                        }
                    end,
                }
            })

            -- null-ls setup for prettier
            local none_ls = require("null-ls")
            local augroup = vim.api.nvim_create_augroup("LspFormatting", { clear = true })

            none_ls.setup({
                sources = {
                    none_ls.builtins.formatting.prettier,
                },
                on_attach = function(client, bufnr)
                    if client.supports_method("textDocument/formatting") then
                        vim.api.nvim_clear_autocmds({ group = augroup, buffer = bufnr })
                        vim.api.nvim_create_autocmd("BufWritePre", {
                            group = augroup,
                            buffer = bufnr,
                            callback = function()
                                vim.lsp.buf.format({ bufnr = bufnr, filter = function(c) return c.name == "null-ls" end })
                            end,
                        })
                    end
                end,
            })

            local cmp_select = { behavior = cmp.SelectBehavior.Select }

            -- remember expanded snippets so <Tab> can re-enter them later
            require('luasnip').setup({ keep_roots = true, exit_roots = false })

            -- <Tab>/<S-Tab> move between snippet placeholders (dir 1/-1), but only
            -- when the cursor is on one; anywhere else they keep their usual action
            local function snippet_jump(dir)
                return cmp.mapping(function(fallback)
                    local luasnip = require('luasnip')
                    local session = require('luasnip.session')
                    local buf = vim.api.nvim_get_current_buf()
                    local before = session.current_nodes[buf]
                    if not pcall(luasnip.activate_node, { strict = true, select = false }) then
                        return fallback()
                    end
                    local node = session.current_nodes[buf]
                    if node.pos == 0 then
                        session.current_nodes[buf] = before -- undo the lookup's activation
                        return fallback() -- on the snippet's end point ($0): nothing left to fill
                    end
                    if node ~= before then
                        luasnip.activate_node({ strict = true }) -- re-entering: select this placeholder
                    elseif luasnip.jumpable(dir) then
                        luasnip.jump(dir)
                    else
                        fallback()
                    end
                end, { 'i', 's' })
            end

            cmp.setup({
                snippet = {
                    expand = function(args)
                        require('luasnip').lsp_expand(args.body) -- For `luasnip` users.
                    end,
                },
                mapping = cmp.mapping.preset.insert({
                    ['<C-p>'] = cmp.mapping.select_prev_item(cmp_select),
                    ['<C-n>'] = cmp.mapping.select_next_item(cmp_select),
                    ['<C-y>'] = cmp.mapping.confirm({ select = true }),
                    ['<Tab>'] = snippet_jump(1),
                    ['<S-Tab>'] = snippet_jump(-1),
                    ["<C-Space>"] = cmp.mapping.complete(),
                }),
                sources = cmp.config.sources({
                    { name = 'nvim_lsp' },
                    { name = 'luasnip' }, -- For luasnip users.
                }, {
                    { name = 'buffer' },
                })
            })

            vim.diagnostic.config({
                -- update_in_insert = true,
                -- pop the message after each jump: (d / )f, and nvim's built-in [d / ]d
                jump = {
                    on_jump = function(_, bufnr)
                        vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
                    end,
                },
                float = {
                    focusable = false,
                    style = "minimal",
                    border = "rounded",
                    source = "always",
                    header = "",
                    prefix = "",
                },
            })

            -- setup basedpyright
            vim.lsp.config('basedpyright', {
                settings = {
                    basedpyright = {
                        analysis = {
                            pythonVersion = "3.12",
                            typeCheckingMode = "off",
                            reportUnusedParameter = "none",
                            reportUnusedFunction = "none",
                        },
                    },
                },
            })
        end,
    }
}

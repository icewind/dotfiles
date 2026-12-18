return {
    src = "folke/which-key.nvim",
    init = function()
        vim.o.timeout = true
        vim.o.timeoutlen = 500
    end,
    opts = {
        win = {
            border = "rounded",
            title_pos = "right"
        }
    },
}

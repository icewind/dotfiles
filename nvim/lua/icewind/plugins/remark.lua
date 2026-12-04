-- code review comments
return {
    "smnatale/remark.nvim",
    opts = {
        -- your configuration comes here
        -- refer to the configuration section below
        open = "vsplit", -- where :RemarkView opens: "vsplit", "split", "tab", "current"
        snippets = true, -- include the commented code
        signs = true,
        sign_text = "▎",
        virtual_text = false, -- the first line of each remark at the end of its code
        github = {
            mode = "copy", -- "run" creates the pending review w/o copy-pasting
            open = false, -- w/ "run", open the PR in the browser to submit the review
        },
    },
    keys = {
        {
            "<leader>mc",
            "<cmd>RemarkComment<cr>",
            mode = { "n", "x" },
            desc = "[R]emark: [C]omment on line/selection",
        },
        { "n", "<leader>mf", "<cmd>RemarkComment!<cr>", desc = "[R]emark: comment on whole [F]ile" },
        { "n", "<leader>md", "<cmd>RemarkDone<cr>", desc = "[R]emark: [D]one, copy review to clipboard" },
    },
}

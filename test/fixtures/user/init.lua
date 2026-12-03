-- test fixture: runs last
vim.g.nvim_clj_user_post_loaded = true
vim.keymap.set('n', '<leader>zz', '<cmd>echo "user map"<CR>', { desc = 'user test map' })

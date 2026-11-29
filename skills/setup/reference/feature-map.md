# Feature map

Read by onboard and by the check fix. Read it when the profile sets `qa.map` and the map file is absent.

## Steps

1. Run `sin-flow-map path <key>`. It prints the map file path.
2. Run `sin-flow-map init <map file>`. It writes the title and the table header. It never changes a file that exists.
3. Dispatch one `sin-flow:read-only-analyst` on the grid role `analyst`. Ask it to list the features of the checkout from the routes, the navigation and the top folders. Cap the list at 40 rows.
4. Tell the analyst the row format. One row for each feature:
   `| feature | behaviour | roles | entry | globs | tickets | updated |`
   - `entry`: routes or entry points.
   - `globs`: space-separated file globs, each one matches a tracked file.
   - `updated`: a date, `YYYY-MM-DD`.
   - No cell stays empty.
5. Write the rows into the map file under the header.
6. Run `sin-flow-map check <map file> <checkout>`. Fix each `MAP` line. Run it again until it prints `MAP ok`.
7. Show the user the map file path.

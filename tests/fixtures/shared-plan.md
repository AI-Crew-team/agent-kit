# Search

Item: ABC-17
Size: M
Parent: none
Integration branch: feat/ABC-17-search
Door: two-way
Mutation: off
After: nothing

## Slices
- ABC-18 Match a title. After: nothing
- ABC-19 Display the results. After: ABC-18 (needs matches)

## Build order
1. ABC-18
2. ABC-19

## Proof
1. An exact match returns the document.
Proof: test | search by title | only the exact match appears

## Must not break
B1. Subfolders stay hidden.
Proof: test | search for a nested title | no results appear

## Release exceptions
none

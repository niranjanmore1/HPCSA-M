#!/bin/bash
declare -A arr=(["key1"]="Value1" ["key2"]="Value2")
echo "${arr[@]}"
echo "${!arr[@]}"
echo "${arr[key1]}"
echo "${#arr[@]}"

for i in ${!arr[@]};do
        echo "${i} = ${arr[$i]}"
done
arr=()                  # create empty array
arr+=("one")            # append one element
arr+=("two" "three")    # append multiple elements
arr+=()                 # no-op: appends nothing

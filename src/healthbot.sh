#!/usr/bin/env bash

#############
# HealthBot #
#-----------################################
# Ridiculously simple server health alerts #
# https://github.com/gazugafan/healthbot   #
############################################

#HealthBot starts by running all .enabled files in this folder to load general configuration or do any other bootstrapping.
#Next, HealthBot runs all .enabled files in the /checks subfolder to check for health problems--adding any problems it finds to a health_problems array.
#Finally, if any problems are found (and alert throttling isn't in effect), HealthBot will run all .enabled files in the /alerts subfolder to alert you of the problems in various ways.

#Configuration for each check and alert is contained right in their respective file.


#path to configuration folder. this folder should contain general configuration files, along with the "checks" and "alerts" subfolders
configuration_path=/etc/healthbot

#path where HealthBot will store a few state files to track alert throttling and consecutive problem counts. there should be no reason to change this.
state_dir=/tmp/healthbot_state















#############################
# HACKERS MAY PROCEED BELOW #
#############################

mkdir -p "$state_dir"

#default general settings (can be overridden in general.enabled)
throttle_alerts=no
global_consecutive_threshold=1

#include general configuration
for f in $configuration_path/*.enabled; do source "$f"; done

#path to stamp file for alert throttling. should be no reason to change
stamp_file="$state_dir/alert_throttle_stamp"

#we'll store all health problems in this array
health_problems=()

#include all checks
for f in $configuration_path/checks/*.enabled; do
    #reset the check's consecutive threshold to 1 before loading
    check_consecutive_threshold=1

    #record how many problems we had before running this check
    pre_count=${#health_problems[@]}

    source "$f"

    #check how many problems we have after running the check
    post_count=${#health_problems[@]}

    check_name=$(basename "$f")
    check_count_file="$state_dir/${check_name}.count"

    if [ "$post_count" -gt "$pre_count" ]; then
        #the check found a problem. increment its consecutive counter...
        if [ -f "$check_count_file" ]; then
            check_count=$(cat "$check_count_file")
        else
            check_count=0
        fi
        check_count=$((check_count + 1))
        echo "$check_count" > "$check_count_file"

        #if the check hasn't failed consecutively enough times, remove the newly added problems from the array for this run...
        if [ "$check_count" -lt "$check_consecutive_threshold" ]; then
            health_problems=("${health_problems[@]:0:$pre_count}")
        fi
    else
        #the check did not find any problems, reset its counter...
        rm -f "$check_count_file"
    fi
done

#used to send all enabled alerts
send_alerts () {
    for f in $configuration_path/alerts/*.enabled; do source "$f"; done
}

#if there are any problems, we may want to send alerts
problems_count=${#health_problems[@]}
global_count_file="$state_dir/global.count"

if [ "$problems_count" -gt 0 ]; then

    #increment global consecutive problems counter
    if [ -f "$global_count_file" ]; then
        global_count=$(cat "$global_count_file")
    else
        global_count=0
    fi
    global_count=$((global_count + 1))
    echo "$global_count" > "$global_count_file"

    #only evaluate alerts if the global consecutive threshold is met
    if [ "$global_count" -ge "$global_consecutive_threshold" ]; then

        #if throttling passes, send alerts
        if [ "$throttle_alerts" = "no" ]; then
            send_alerts
        elif [ "$throttle_alerts" = "first" ]; then
            if [ ! -f "$stamp_file" ]; then
                touch -d '1 June 2010 12:00' "$stamp_file"
                send_alerts
            fi
        else
            [ ! -f "$stamp_file" ] && touch -d '1 June 2010 12:00' "$stamp_file" #create stamp file if we haven't yet
            cur_time=$(date +%s)
            stamp_time=$(stat "$stamp_file" -c %Y)
            time_diff=$(expr $cur_time - $stamp_time)
            if [ "$time_diff" -gt "$throttle_alerts" ]; then
                touch "$stamp_file"
                send_alerts
            fi
        fi
    fi
else
    #if problems have cleared, clear the global count and the throttle stamp file
    rm -f "$global_count_file"
	rm -f "$stamp_file"
fi

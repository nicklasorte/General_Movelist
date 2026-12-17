function [cell_miti_list]=pre_sort_movelist_rev22_miti_clutter_mc_chunks_app(app,move_list_reliability,point_idx,sim_number,mc_size,radar_beamwidth,base_protection_pts,radar_threshold,mc_percentile,sim_array_list_bs,data_label1,reliability,norm_aas_zero_elevation_data,string_prop_model,array_mitigation,tf_opt,min_azimuth,max_azimuth,neighborhood_radius,custom_antenna_pattern,cell_aas_dist_data,cell_sim_data,sim_folder,parallel_flag,tf_man_azi_step,azimuth_step,move_list_margin,tf_server_status)
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%Move List Function with Neighborhoor Cut
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%Check for Move List File, if none, save place holder
num_miti=length(array_mitigation);
move_sort_file_name=strcat(string_prop_model,'_cell_miti_move_sort_sim_array_list_bs_',num2str(min(move_list_reliability)),'_',num2str(max(move_list_reliability)),'_',num2str(point_idx),'_',num2str(sim_number),'_',num2str(mc_size),'_',num2str(num_miti),'_',num2str(neighborhood_radius),'km.mat')
[var_exist_move_sort]=persistent_var_exist_with_corruption(app,move_sort_file_name);
if var_exist_move_sort==2
    %%%%%%%%%%%load
    retry_load=1;
    while(retry_load==1)
        try
            load(move_sort_file_name,'cell_miti_list')
            retry_load=0;
        catch
            retry_load=1;
            pause(1)
        end
    end
else

    % % % % %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%This is where we define the num_chunks, (Moved to later, just in time)
    % % % % [num_chunks,cell_sim_chunk_idx,array_rand_chunk_idx]=dynamic_mc_chunks_rev1(app,mc_size);

    tic;
    %%%%%%Persistent Load
    disp_progress(app,strcat('Inside Presort Miti ML: Loading Pathloss'))

    file_name_pathloss=strcat(string_prop_model,'_pathloss_',num2str(point_idx),'_',num2str(sim_number),'_',data_label1,'.mat');
    retry_load=1;
    while(retry_load==1)
        try
            load(file_name_pathloss,'pathloss')
            retry_load=0;
        catch
            retry_load=1;
            pause(1)
        end
    end

    file_name_clutter=strcat('P2108_clutter_loss_',num2str(point_idx),'_',num2str(sim_number),'_',data_label1,'.mat');
    retry_load=1;
    while(retry_load==1)
        try
            load(file_name_clutter,'clutter_loss')
            retry_load=0;
        catch
            retry_load=1;
            pause(1)
        end
    end

    %%%%%%%% Cut the reliabilities that we will use for the move list
    %disp_progress(app,strcat('Inside Pre_sort_ML rev8 Line62: Cutting Reliabilities'))
    size(pathloss)
    [rel_first_idx]=nearestpoint_app(app,min(move_list_reliability),reliability);
    [rel_second_idx]=nearestpoint_app(app,max(move_list_reliability),reliability);
    if strcmp(string_prop_model,'TIREM')
        % % % % if TIREM, we wont cut the reliabilites because there are none to cut.
    else
        pathloss=pathloss(:,[rel_first_idx:rel_second_idx]);
    end
    size(pathloss)
    [pathloss]=fix_inf_pathloss_rev1(app,pathloss);

    %%%%%%%% Cut the reliabilities that we will use for the move list
    %size(clutter_loss)
    [rel_first_idx]=nearestpoint_app(app,min(move_list_reliability),reliability);
    [rel_second_idx]=nearestpoint_app(app,max(move_list_reliability),reliability);
    clutter_loss=clutter_loss(:,[rel_first_idx:rel_second_idx]);
    %size(clutter_loss)

    %%%%'Cut the base stations and pathloss to be only within the search distance'
    %disp_progress(app,strcat('Inside Pre_sort_ML rev8 Line75: Cutting Base Stations'))
    sim_pt=base_protection_pts(point_idx,:);
    bs_distance=deg2km(distance(sim_pt(1),sim_pt(2),sim_array_list_bs(:,1),sim_array_list_bs(:,2)));
    keep_idx=find(bs_distance<=neighborhood_radius);
    horzcat(length(bs_distance),length(keep_idx))

    %%%%%%%%Cut the pathloss
    pathloss=pathloss(keep_idx,:);
    size(pathloss)
    %%%%%%%%Cut the clutter
    clutter_loss=clutter_loss(keep_idx,:);

    size(sim_array_list_bs)
    sim_array_list_bs=sim_array_list_bs(keep_idx,:);
    size(sim_array_list_bs)

    %%%%%%%%%%%%Might need to create the sorted list before we move into the move list calculation, a sort of step 1b.
    %%%%array_list_bs  %%%%%%%1) Lat, 2)Lon, 3)BS height, 4)BS EIRP 5) Unique ID
    %%%%%%Creating a sorted move list for each protection point is not optimial but it allows the calculations to be done in parallel.

    % % %     sim_array_list_bs(1,:)
    % % %     '1Lat'
    % % %     '2Lon'
    % % %     '7 azimuth sector'
    % % %     '6: NLCD 1-3'
    % % %

    %%%%%%%Take into consideration the sector/azimuth off-axis gain
    [bs_azi_gain,array_bs_azi_data]=off_axis_gain_bs2fed_rev1(app,base_protection_pts,point_idx,sim_array_list_bs,norm_aas_zero_elevation_data);
    %%%%%%array_bs_azi_data --> 1) bs2fed_azimuth 2) sector_azi 3) azi_diff_bs 4) mod_azi_diff_bs 5) bs_azi_gain  %%%%%%%%This is the data to save and export to the excel

    [mid_idx]=nearestpoint_app(app,50,move_list_reliability);
    mid_pathloss_dB=pathloss(:,mid_idx);
    mid_clutter_loss=clutter_loss(:,mid_idx);
    size(mid_clutter_loss)
    temp_pr_dbm=sim_array_list_bs(:,4)-mid_pathloss_dB-mid_clutter_loss+bs_azi_gain;  %%%%%%%%%%%Non-Mitigation EIRP - Pathloss + BS Azi Gain = Power Received at Federal System


    %%%'need to check if the norm_aas_zero_elevation_data and the 50th percentile cell_aas_dist_data are the same'
    array_aas_dist_data=cell_aas_dist_data{2};
    aas_dist_azimuth=cell_aas_dist_data{1};

    %%%%%%%%%%We just have to make a new bs_eirp_dist based on the azimuth
    %%%%%%%%%%of the base station antenna offset to the federal point.
    mod_azi_diff_bs=array_bs_azi_data(:,4);
    min(mod_azi_diff_bs)
    max(mod_azi_diff_bs)
    %%%%%%%%%Find the azimuth off-axis antenna loss
    [nn_azi_idx]=nearestpoint_app(app,mod_azi_diff_bs,aas_dist_azimuth); %%%%%%%Nearest Azimuth Idx

    %%%%%%%%Now create a super_array_bs_eirp_dist with array_aas_dist_data which will be used in the same way as bs_eirp_dist
    super_array_bs_eirp_dist=array_aas_dist_data(nn_azi_idx, :);
    %size(super_array_bs_eirp_dist)

    if tf_opt==0
        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%Not optimized, but similar to what CBRS does.
        %%%%%%%%%%%%%Quite a bit quicker than the near-opt move list.
        tic;
        [~,sort_bs_idx]=sort(temp_pr_dbm,'descend'); %%%Sort power received at radar, and then this is the order of turn off.
        toc; %%%%%Elapsed time is 0.000862 seconds.
    else
        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%Near-Optimal Move List Function Start
        %%%%%%Not optimal when we do it separately for all protection points. But this allows us to calculate the protection points in parallel.
        %%%%%%To get closer to optimal, need to have all the temp_pr_dbm for all the protection points. This can be a large array, especially when there are 180~240 azimuths per point.
        %%%%%%But then each protection point is not calculated in parallel, but as one large calculation.
        %%%%%%%%This calculation might take 90 seconds, compared to milliseconds for the CBRS sorted move list.

        tf_calc_opt_sort=0  %%%%%%To be used to re-calculate.
        [opt_sort_bs_idx,array_max_agg,array_uuid]=near_opt_sort_idx_rev5(app,data_label1,point_idx,tf_calc_opt_sort,radar_beamwidth,neighborhood_radius,sim_array_list_bs,base_protection_pts,temp_pr_dbm,string_prop_model,custom_antenna_pattern,min_azimuth,max_azimuth);
        sort_bs_idx=opt_sort_bs_idx; %%%%%%%%%%Use the "Near-Optimal Approach
        'calculated near-opt'
    end


    if any(isnan(sort_bs_idx))
        %disp_progress(app,strcat('Error: PAUSE: Inside Pre_sort_ML rev8 Line 133: NaN Error on sort_bs_idx'))
        pause;
    end

    %%%sort_mid_pr_dBm(1:10)
    tic;
    sort_sim_array_list_bs=sim_array_list_bs(sort_bs_idx,:);
    sort_full_Pr_dBm=sim_array_list_bs(sort_bs_idx,4)-pathloss(sort_bs_idx,:)+bs_azi_gain(sort_bs_idx); %%%%%%%%%%%Non-Mitigation EIRP - Pathloss + BS Azi Gain = Power Received at Federal System
    sort_clutter_loss=clutter_loss(sort_bs_idx,:);
    toc;

    if any(isnan(bs_azi_gain))
        find(isnan(bs_azi_gain))
        %disp_progress(app,strcat('Error: PAUSE: Inside Pre_sort_ML rev8 Line 145: NaN error on bs_azi_gain'))
        pause;
    end

    if any(isnan(pathloss))
        find(isnan(pathloss))
        %disp_progress(app,strcat('Error: PAUSE: Inside Pre_sort_ML rev8 Line 151: NaN error on pathloss'))
        pause;
    end

    if any(isnan(sim_array_list_bs(:,4)))
        find(isnan(sim_array_list_bs(:,4)))
        %disp_progress(app,strcat('Error: PAUSE: Inside Pre_sort_ML rev8 Line 157: NaN error on sim_array_list_bs(:,4)'))
        pause;
    end

    if any(isnan(sort_full_Pr_dBm))
        sort_full_Pr_dBm
        %find(isnan(sort_full_Pr_dBm(:,1)))
        %disp_progress(app,strcat('Error: PAUSE: Inside Pre_sort_ML rev8 Line 164: NaN error on sort_full_Pr_dBm'))
        pause;
    end


    %%%%%%%This cell is the only addition from part2
    cell_miti_list=cell(num_miti+1,5);  %%%%1)Move list with EIRP Change 2)IDX of sort 3)Mitigations, 4)Min IDX, 5)Max IDX
    if isempty(sort_full_Pr_dBm)
        %disp_progress(app,strcat('Inside Pre_sort_ML rev8 Line 194: Empty sort_full_Pr_dBm'))
        move_list_turn_off_idx=NaN(1,1);
        move_list_turn_off_idx=move_list_turn_off_idx(~isnan(move_list_turn_off_idx));
    else
        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
        %%%%%%%%%%%%%%%This is where we put the Generalized Move List
        %disp_progress(app,strcat('Inside Pre_sort_ML rev8 Line 200: Starting to Calculate the Move List'))

        %%%%%%%%%%%%%%%%Calculate the simualation azimuths
        [array_sim_azimuth,num_sim_azi]=calc_sim_azimuths_rev3_360_azimuths_app(app,radar_beamwidth,min_azimuth,max_azimuth);

        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%Calculate Each Base Station Azimuth
        sim_pt=base_protection_pts(point_idx,:);
        bs_azimuth=azimuth(sim_pt(1),sim_pt(2),sort_sim_array_list_bs(:,1),sort_sim_array_list_bs(:,2));

        %%%%%%%%%Need to calculate the off-axis
        %%%%%%%%%gain when we take

        %%%%%%%%Rand Seed1 for MC Iterations and Move List Calculation
        tempx=ceil(rand(1)*mc_size);
        tempy=ceil(rand(1)*mc_size);
        rand_seed1=tempx+tempy;
        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%


        %%%%%%%%%%%%%%Generate MC Iterations and Calculate Move List
        %%%Preallocate
        %array_turn_off_size=NaN(mc_size,1);
        %secondary_turn_off_size=NaN(mc_size,1);
        %[num_tx,~]=size(sort_sim_array_list_bs);

        %array_off_axis_loss_fed=NaN(num_tx,num_sim_azi);%%%%%Export this in the excel file. Only do this for the first monte carlo iteration
        %array_sort_mc_dBm=NaN(num_tx,num_sim_azi);%%%%%Export this in the excel file. Only do this for the first monte carlo iteration
        %disp_progress(app,strcat('Inside Pre_sort_ML rev8 Line 234: Entering the Monte Carlo Loop'))
        num_miti=length(array_mitigation);

        [tf_second_data,radar2threshold,mc_per2]=find_tf_secondary_rev1(app,cell_sim_data,sim_folder)

        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%This is where we define the num_chunks,
        [num_chunks,cell_sim_chunk_idx,array_rand_chunk_idx]=dynamic_mc_chunks_rev1(app,mc_size);

        rev_array_mitigation=fliplr(array_mitigation);
        for miti_idx=1:1:num_miti
            miti_idx
            %%%%%%%%%%Apply Mitigation here
            temp_miti_dB=rev_array_mitigation(miti_idx);
            sort_full_Pr_dBm_miti=sort_full_Pr_dBm-temp_miti_dB; %%%%%%%%Apply current mitigations to all base stations.
            if miti_idx>1
                %%%%%%%%%%%%%%%%Apply Past mitigations
                for miti_row_idx=1:1:(miti_idx-1)
                    temp_uni_miti_idx=cell_miti_list{miti_row_idx,2};
                    cell_miti_list
                    [num_rows,num_col]=size(sort_full_Pr_dBm)
                    if miti_row_idx==1
                        sort_full_Pr_dBm_miti(temp_uni_miti_idx,:)=sort_full_Pr_dBm(temp_uni_miti_idx,:)-99999;  %%%%%%%This is the experiment
                    else
                        %%%%Apply the past mitigations
                        past_miti_dB=cell_miti_list{miti_row_idx-1,3};
                        sort_full_Pr_dBm_miti(temp_uni_miti_idx,:)=sort_full_Pr_dBm(temp_uni_miti_idx,:)-past_miti_dB;
                    end
                    [after_num_rows,after_num_col]=size(sort_full_Pr_dBm)
                end
                %%%%%%%%%%%%%We are setting it to the max, since we typically set it to 0
                %%%%%%Empty problem
                temp_cell_max_idx=cell_miti_list(:,5);
                temp_cell_max_idx=temp_cell_max_idx(~cellfun('isempty',temp_cell_max_idx));
                low_idx=max(cell2mat(temp_cell_max_idx));
            else
                low_idx=0;
            end

            if isempty(low_idx)
                low_idx=0;
            end
            'This should the be the mitigations levels'
            unique(diff(horzcat(sort_full_Pr_dBm_miti(1,:),sort_full_Pr_dBm(1,:)),1,2))
            custom_label=strcat('part3_miti',num2str(temp_miti_dB))
            single_search_dist=neighborhood_radius;  %%%%For the move list, we set this input in the name

            %for mc_iter=1:1:mc_size . . . .
            %'start here with the Monte carlo'


            %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
            %%%%%%%%%%%%%%%%%This is where we break the mc_iter into chunks, like pathloss

            [hWaitbar_ml_mc_chunks,hWaitbarMsgQueue_ml_mc_chunks]= ParForWaitbarCreateMH_time('MoveList MC Chunks: ',num_chunks);    %%%%%%% Create ParFor Waitbar, this one covers points and chunks
            %%%%'This is where we create the chunks and do a parfor and then stitch together with a for loop'
            if parallel_flag==1
                disp_progress(app,strcat('Pause: Need to create the parfor function in the Miti ML'))
                pause;
                parfor chunk_idx=1:num_chunks  %%%%%%%%%Parfor
                    %parfor_randchunk_ml_rev1_mc_same(app,move_sort_file_name,sim_folder,cell_sim_data,sort_full_Pr_dBm,sort_sim_array_list_bs,super_array_bs_eirp_dist,array_rand_chunk_idx,chunk_idx,point_idx,sim_number,data_label1,radar_beamwidth,min_azimuth,max_azimuth,base_protection_pts,cell_sim_chunk_idx,rand_seed1,sort_clutter_loss,custom_antenna_pattern,single_search_dist,tf_man_azi_step,azimuth_step,move_list_reliability,radar_threshold,move_list_margin,parallel_flag);
                    parfor_randchunk_ml_rev2_mitipart2(app,move_sort_file_name,sim_folder,cell_sim_data,sort_full_Pr_dBm_miti,sort_sim_array_list_bs,super_array_bs_eirp_dist,array_rand_chunk_idx,chunk_idx,point_idx,sim_number,data_label1,radar_beamwidth,min_azimuth,max_azimuth,base_protection_pts,cell_sim_chunk_idx,rand_seed1,sort_clutter_loss,custom_antenna_pattern,single_search_dist,tf_man_azi_step,azimuth_step,move_list_reliability,radar_threshold,move_list_margin,parallel_flag,custom_label);
                    hWaitbarMsgQueue_ml_mc_chunks.send(0);
                end
                server_status_rev2(app,tf_server_status) %%%%%%%%%%Send an update after we done all the heavy computation
            end

            % % 'start here part 3, need to convert the part 2 to part3'
            % % 'just need to have new subchunk names and push the new sort_full_Pr_dBm_miti into the link budget '
            %%%%%%%%%Then Assemble with for loop
            cell_ml_check_primary=cell(num_chunks,1);  %%%%Primary and Secondary
            cell_ml_check_second=cell(num_chunks,1);
            for chunk_idx=1:num_chunks  %%%%%%%%%Parfor
                temp_parallel_flag=0;
                %[sub_array_ml_turnoff_mc,sub_array_ml_turnoff_mc_secondary]=parfor_randchunk_ml_rev1_mc_same(app,move_sort_file_name,sim_folder,cell_sim_data,sort_full_Pr_dBm,sort_sim_array_list_bs,super_array_bs_eirp_dist,array_rand_chunk_idx,chunk_idx,point_idx,sim_number,data_label1,radar_beamwidth,min_azimuth,max_azimuth,base_protection_pts,cell_sim_chunk_idx,rand_seed1,sort_clutter_loss,custom_antenna_pattern,single_search_dist,tf_man_azi_step,azimuth_step,move_list_reliability,radar_threshold,move_list_margin,temp_parallel_flag);
                [sub_array_ml_turnoff_mc,sub_array_ml_turnoff_mc_secondary]=parfor_randchunk_ml_rev2_mitipart2(app,move_sort_file_name,sim_folder,cell_sim_data,sort_full_Pr_dBm_miti,sort_sim_array_list_bs,super_array_bs_eirp_dist,array_rand_chunk_idx,chunk_idx,point_idx,sim_number,data_label1,radar_beamwidth,min_azimuth,max_azimuth,base_protection_pts,cell_sim_chunk_idx,rand_seed1,sort_clutter_loss,custom_antenna_pattern,single_search_dist,tf_man_azi_step,azimuth_step,move_list_reliability,radar_threshold,move_list_margin,parallel_flag,custom_label);
                sub_point_idx=array_rand_chunk_idx(chunk_idx);
                cell_ml_check_primary{sub_point_idx}=sub_array_ml_turnoff_mc;
                cell_ml_check_second{sub_point_idx}=sub_array_ml_turnoff_mc_secondary;
                if parallel_flag==0
                    hWaitbarMsgQueue_ml_mc_chunks.send(0);%%%%%%%Decrement the waitbar
                end
            end
            server_status_rev2(app,tf_server_status) %%%%%%%%%%Send an update after we done all the heavy computation

            %clc;
            % 'cell_ml_check_primary'
            % cell_ml_check_primary{:}
            % 'cell_ml_check_second'
            % cell_ml_check_second{:} 

            %%%%%%%%%%%%%%MC Iterations and Calculated Move List
            array_turn_off_size=sort(vertcat(cell_ml_check_primary{:}))
            secondary_turn_off_size=sort(vertcat(cell_ml_check_second{:}))

            turn_off_size95=ceil(prctile(sort(array_turn_off_size),mc_percentile)) %%%%This was interp between points, so need to ceiling it.

            %%%%%%%%%'need to have the presort move list size determined by both thresholds'
            if tf_second_data==1
                turn_off_size_second=ceil(prctile(sort(secondary_turn_off_size),mc_per2)) %%%%This was interp between points, so need to ceiling it.
                horzcat(turn_off_size95,turn_off_size_second)
                turn_off_size95=max(horzcat(turn_off_size95,turn_off_size_second))
                %%%'take the max'
            end

            % 'check'
            % pause;

            % 'DONE: need to check turn_off_size95 for the turn_off_size_second that has NaN'
            % pause;


            f2=figure;
            hold on;
            plot(sort(array_turn_off_size),':r')
            xline(length(array_turn_off_size)*mc_percentile/100,'-r','LineWidth',2)
            if tf_second_data==1
                xline(length(array_turn_off_size)*mc_per2/100,'-g','LineWidth',2)
                plot(sort(secondary_turn_off_size),':g')
            end
            yline(turn_off_size95,'-k','LineWidth',2)
            grid on;
            pause(0.1)
            filename1=strcat(custom_label,'_movelist_',num2str(point_idx),'_',num2str(single_search_dist),'km.png');
            retry_save=1;
            while(retry_save==1)
                try
                    saveas(gcf,char(filename1))
                    retry_save=0;
                catch
                    retry_save=1;
                    pause(1)
                end
            end
            pause(0.1);
            close(f2)
            % 'Check percentile'
            % pause;


            if turn_off_size95==0
                move_list_turn_off_idx=NaN(1,1);
                move_list_turn_off_idx=move_list_turn_off_idx(~isnan(move_list_turn_off_idx));
                %disp_progress(app,strcat('Error: Pause: Inside Pre_sort_ML rev8 Line 301: Check the empty move_list_idx'))
                'Error: Inside Pre_sort_ML rev8 Line 301: Check the empty move_list_idx'
                %pause;
            else
                %move_list_turn_off_idx=1:1:turn_off_size95;
                [num_tx_full,~]=size(sort_sim_array_list_bs);
                conservative_turn_off=min(turn_off_size95+1,num_tx_full);
                move_list_turn_off_idx=(low_idx+1):1:conservative_turn_off;  %%%%%%%low_idx+1, since we set it to the last affected tx
            end

            miti_idx
            if miti_idx>1
                %%%%%%%%%%%%%%%%Find the Unique
                temp_cell=cell_miti_list([1:1:(miti_idx-1)],2);
                temp_cell_size_before=cell2mat(cellfun(@size,temp_cell,'UniformOutput',false));
                for n = 1:length(temp_cell)
                    temp_cell{n} = reshape(temp_cell{n}, numel(temp_cell{n}),1);
                end
                temp_cell_size_after=cell2mat(cellfun(@size,temp_cell,'UniformOutput',false));
                all_past_idx=unique(vertcat(temp_cell{:}));
                all_past_idx=all_past_idx(~isnan(all_past_idx));
            else
                all_past_idx=NaN(1,1);
                all_past_idx=all_past_idx(~isnan(all_past_idx));
            end

            if isempty(move_list_turn_off_idx)
                %%%'empty move_list_turn_off_idx'
                move_sort_sim_array_list_bs_setxor=sort_sim_array_list_bs(move_list_turn_off_idx,:);
            else
                move_sort_sim_array_list_bs_setxor=sort_sim_array_list_bs(move_list_turn_off_idx,:);
                move_sort_sim_array_list_bs_setxor(:,4)=move_sort_sim_array_list_bs_setxor(:,4)-temp_miti_dB;
            end

            if ~isempty(move_sort_sim_array_list_bs_setxor)
                if miti_idx==1
                    %%%These are turned off
                    move_sort_sim_array_list_bs_setxor(:,4)=move_sort_sim_array_list_bs_setxor(:,4)-99999; %%%%%Off
                else
                    %%%%%%%Use sort_full_Pr_dBm
                    past_miti_dB=rev_array_mitigation(miti_idx-1);
                    move_sort_sim_array_list_bs_setxor(:,4)=sort_sim_array_list_bs(move_list_turn_off_idx,4)-past_miti_dB; %%%%What was the original EIRP?
                end
            end


            cell_miti_list{miti_idx,1}=move_sort_sim_array_list_bs_setxor;
            cell_miti_list{miti_idx,2}=move_list_turn_off_idx;
            cell_miti_list{miti_idx,3}=temp_miti_dB;
            cell_miti_list{miti_idx,4}=min(move_list_turn_off_idx); %%%%%%Since we are changing this to be the low_idx
            cell_miti_list{miti_idx,5}=max(move_list_turn_off_idx);

            % % % cell_miti_list
            % % % 'check'
            % % % pause;

            %%%'Need to clean up the waittimer at the end of each miti loop'
            try
                delete(hWaitbarMsgQueue_ml_mc_chunks);
                close(hWaitbar_ml_mc_chunks);
            catch
            end
        end  %%%%%%End of miti loop

        cell_miti_list

        % % % 'check'
        % % % pause;


        %%%%%%%%%%%%%% 'Need to add a final column of those not turned off.'
        [num_bs,~]=size(sort_sim_array_list_bs)
        %%%all_past_idx=unique(cell2mat(cell_miti_list([1:1:(miti_idx)],2)));

        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%Fix for the concat error
        temp_cell=cell_miti_list([1:1:(miti_idx)],2);
        temp_cell_size_before=cell2mat(cellfun(@size,temp_cell,'UniformOutput',false));
        for n = 1:length(temp_cell)
            temp_cell{n} = reshape(temp_cell{n}, numel(temp_cell{n}),1);
        end
        %temp_cell
        temp_cell_size_after=cell2mat(cellfun(@size,temp_cell,'UniformOutput',false));
        %temp_cell{:}
        %vertcat(temp_cell{:})
        %%%cell2mat(temp_cell)
        all_past_idx=unique(vertcat(temp_cell{:}));
        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%


        %%%%'Need to check format of cell for consistency'

        all_past_idx=all_past_idx(~isnan(all_past_idx));
        move_list_setxor_idx=setxor(all_past_idx,[1:1:num_bs]);
        move_sort_sim_array_list_bs_setxor=sort_sim_array_list_bs(move_list_setxor_idx,:);
        horzcat(max(sort_sim_array_list_bs(:,4)),max(move_sort_sim_array_list_bs_setxor(:,4)))
        cell_miti_list{end,1}=move_sort_sim_array_list_bs_setxor;
        cell_miti_list{end,2}=move_list_setxor_idx';
        cell_miti_list{end,3}=NaN(1,1);
        cell_miti_list{end,4}=min(move_list_setxor_idx);
        cell_miti_list{end,5}=max(move_list_setxor_idx);

        %%%%%%Save the move list
        %%%%%Save master_turn_off_idx, Persistent Save
        retry_save=1;
        while(retry_save==1)
            try
                save(move_sort_file_name,'cell_miti_list')
                retry_save=0;
            catch
                retry_save=1;
                pause(1)
            end
        end

        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%'This is where we then clean up the single point'
        %%%%%%%%%%%%Double check that it is there.
        tf_file_check_loop=1;
        while(tf_file_check_loop==1)
            try
                [var_exist2]=persistent_var_exist_with_corruption(app,move_sort_file_name);
                pause(0.1);
            catch
                var_exist2=0;
                pause(0.1)
            end
            if var_exist2==2
                tf_file_check_loop=0
            else
                tf_file_check_loop=1
                pause(10)
            end
        end

        cell_miti_list
        % 'stop before deleting'
        % pause;

        if var_exist2==2
            %%%%%%%%%Loop for deleting
            for sub_point_idx=1:num_chunks
                for miti_idx=1:1:num_miti
                    miti_idx
                    %%%%%%%%%%Apply Mitigation here
                    temp_miti_dB=rev_array_mitigation(miti_idx);
                    custom_label=strcat('part3_miti',num2str(temp_miti_dB))

                    file_name_ml_turnoff_chunk=strcat(custom_label,'_sub_',num2str(sub_point_idx),'_array_ml_mc_turnoff_',num2str(point_idx),'_',num2str(sim_number),'_',data_label1,'_',num2str(single_search_dist),'km.mat');
                    file_name_ml_turnoff_chunk_second=strcat(custom_label,'_sub_',num2str(sub_point_idx),'_array_ml_mc_turnoff_secondary_',num2str(point_idx),'_',num2str(sim_number),'_',data_label1,'_',num2str(single_search_dist),'km.mat');

                    %file_name_ml_turnoff_chunk=strcat('sub_',num2str(sub_point_idx),'_array_ml_mc_turnoff_',num2str(point_idx),'_',num2str(sim_number),'_',data_label1,'_',num2str(single_search_dist),'km.mat');
                    persistent_delete_rev1(app,file_name_ml_turnoff_chunk)

                    %file_name_ml_turnoff_chunk_second=strcat('sub_',num2str(sub_point_idx),'_array_ml_mc_turnoff_secondary_',num2str(point_idx),'_',num2str(sim_number),'_',data_label1,'_',num2str(single_search_dist),'km.mat');
                    persistent_delete_rev1(app,file_name_ml_turnoff_chunk_second)
                end
            end
        end
        %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%End of clean up

        [num_rows,~]=size(cell_miti_list)
        color_set=plasma(num_rows);
        %%%%%%%%%%%%%%%%Original Linear Heat Map Color set
        f1=figure;
        for i=num_rows:-1:1
            temp_latlon=cell_miti_list{i,1};
            %geoplot(temp_latlon(:,1),temp_latlon(:,2),'o','Color',color_set(i,:))
            geoscatter(temp_latlon(:,1),temp_latlon(:,2),10,color_set(i,:),'filled');
            hold on;
        end
        h = colorbar;
        ylabel(h, 'Margin [dB]')
        colorbar_labels=cell2mat(cell_miti_list(:,3))
        num_labels=length(colorbar_labels)*2+1;
        cell_bar_label=cell(num_labels,1);
        counter=0;
        for miti_idx=2:2:num_labels
            counter=counter+1;
            if isnan(colorbar_labels(counter))
                cell_bar_label{miti_idx}=strcat(num2str(colorbar_labels(counter)));
            else
                cell_bar_label{miti_idx}=strcat(num2str(colorbar_labels(counter)),'dB');
            end
        end
        bar_tics=linspace(0,1,num_labels);
        h = colorbar('Location','eastoutside','Ticks',bar_tics,'TickLabels',cell_bar_label);
        colormap(f1,color_set)
        grid on;
        title({strcat('Mitigation Turnoff')})
        pause(0.1)
        %geobasemap landcover
        geobasemap streets-light%landcover
        f1.Position = [100 100 1200 900];
        pause(1)
        filename1=strcat('Miti_turnoff_22_',data_label1,'_',num2str(point_idx),'.png');
        saveas(gcf,char(filename1))
        pause(1);
        close(f1)
    end
    toc;
end

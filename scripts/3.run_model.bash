#!/bin/bash 

#-----------------------------------------------------------------------------#
# !SCRIPT: run_model
#
# !DESCRIPTION:
#     Script to run the MONAN model over the forecast horizon.
#     
#     Performs the following tasks:
# 
#        o VCheck all input files before 
#        o Creates the submition script
#        o Submit the model
#        o Veriffy all files generated
#        
#
#-----------------------------------------------------------------------------#

# Usage instructions: -------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [ $# -ne 4 -a $# -ne 1 ]
then
   echo ""
   echo "Instructions: execute the command below"
   echo ""
   echo "${0} [EXP_NAME/OP] RESOLUTION LABELI FCST"
   echo ""
   echo "EXP_NAME    :: Forcing: GFS"
   echo "RESOLUTION  :: number of points in resolution model grid, e.g: 1024002  (24 km)"
   echo "LABELI      :: Initial date YYYYMMDDHH, e.g.: 2024010100"
   echo "FCST        :: Forecast hours, e.g.: 24 or 36, etc."
   echo ""
   echo "24 hour forecast example for 24km:"
   echo "${0} GFS 1024002 2024010100 24"
   echo "48 hour forecast example for 120km:"
   echo "${0} GFS   40962 2024010100 48"
   echo ""

   exit
fi
#----------------------------------------------------------------------------------------------------


# Load the MONAN environment configuration: ---------------------------------------------------------
#----------------------------------------------------------------------------------------------------
echo ""
echo -e "\033[1;32m==>\033[0m Moduling environment for MONAN model...\n"
. setenv.bash

echo ""
echo "---- Run Model ----"
echo ""
#----------------------------------------------------------------------------------------------------


# Input variables: ----------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
EXP=${1};         #EXP=GFS
RES=${2};         #RES=1024002
YYYYMMDDHHi=${3}; #YYYYMMDDHHi=2024012000
FCST=${4};        #FCST=6
mkdir -p ${DATAOUT}/${YYYYMMDDHHi}/Model/logs
#----------------------------------------------------------------------------------------------------


# Local variables: ----------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
start_date=${YYYYMMDDHHi:0:4}-${YYYYMMDDHHi:4:2}-${YYYYMMDDHHi:6:2}_${YYYYMMDDHHi:8:2}:00:00
cores=${MODEL_ncores}
hhi=${YYYYMMDDHHi:8:2}
NLEV=55
CONFIG_CONV_INTERVAL="00:15:00"
CONFIG_CONV_INTERVAL_SEC=$(echo "${CONFIG_CONV_INTERVAL}" | awk -F: '{print ($1 * 3600) + ($2 * 60) + $3}')
VARTABLE=".OPER"
export DIRRUN=${DIRHOMED}/run.${YYYYMMDDHHi}; rm -fr ${DIRRUN}; mkdir -p ${DIRRUN}
#----------------------------------------------------------------------------------------------------


# Variables for flex outpout interval from streams.atmosphere: --------------------------------------
#----------------------------------------------------------------------------------------------------
t_strout=$(cat ${SCRIPTS}/namelists/streams.atmosphere.TEMPLATE | sed -n '/<stream name="diagnostics"/,/<\/stream>/s/.*output_interval="\([^"]*\)".*/\1/p')
t_stroutsec=$(echo ${t_strout} | awk -F: '{print ($1 * 3600) + ($2 * 60) + $3}')
t_strouthor=$(echo "scale=4; (${t_stroutsec}/60)/60" | ${BC})
#----------------------------------------------------------------------------------------------------


# Format to HH:MM:SS t_strout (output_interval): ----------------------------------------------------
#----------------------------------------------------------------------------------------------------
IFS=":" read -r h m s <<< "${t_strout}"
printf -v t_strout "%02d:%02d:%02d" "$h" "$m" "$s"
# From now on, CONFI_LEN_DISP becames cte = 0.0, pickin up this value from static file.
#----------------------------------------------------------------------------------------------------


# Calculating default parameters for different resolutions: -----------------------------------------
#----------------------------------------------------------------------------------------------------
# GLOBAL meshes
if [[ "$RES" == "2562" ]]; then        #480Km
   CONFIG_DT=1800
elif [[ "$RES" == "10242" ]]; then     #240Km
   CONFIG_DT=1200
elif [[ "$RES" == "40962" ]]; then     #120Km
   CONFIG_DT=600.0
elif [[ "$RES" == "163842" ]]; then    #60Km
   CONFIG_DT=300.0
elif [[ "$RES" == "655362" ]]; then    #30Km
   CONFIG_DT=180.0
elif [[ "$RES" == "1024002" ]]; then   #24Km
   CONFIG_DT=150.0
elif [[ "$RES" == "2621442" ]]; then   #15Km
   CONFIG_DT=90.0
elif [[ "$RES" == "5898242" ]]; then   #10Km
   CONFIG_DT=60.0
elif [[ "$RES" == "23592962" ]]; then  #5km
   CONFIG_DT=30.0
elif [[ "$RES" == "65536002" ]]; then  #3Km
   CONFIG_DT=18.0

# REGIONAL mesh
elif [[ "$RES" == "30km_LAC_REG" ]]; then #30 Km (AMS + Caribe)
   CONFIG_DT=180.0
elif [[ "$RES" == "10km_LAC_REG" ]]; then #10 Km (AMS + Caribe)
   CONFIG_DT=60.0
elif [[ "$RES" == "05km_LAC_REG" ]]; then #5 Km (AMS + Caribe)
   CONFIG_DT=30.0
elif [[ "$RES" == 15km_*_REG ]]; then     #All 15 Km meshes
   CONFIG_DT=90.0
else

    # Calculating CONFIG_DT for personalized mesh.
    echo -e "Calculating CONFIG_DT for personalized mesh... \n"
    export RES=${RES}
    GRIDFILE=${DATAIN}/fixed/x1.${RES}.grid.nc
    MESH_RES_RAD=$(source "${STOOLS}/cmd-ncdump")
    MESH_RES_KM=$(awk -v res="${MESH_RES_RAD}" 'BEGIN {printf "%.0f", res * 6371.0}')
    CONFIG_DT_CALC=$((MESH_RES_KM * 6))
   # Check for divisibility by the convection interval
    if (( CONFIG_CONV_INTERVAL_SEC % CONFIG_DT_CALC == 0 )); then
        CONFIG_DT=${CONFIG_DT_CALC}
    else
        CONFIG_DT=$(awk -v dt="${CONFIG_DT_CALC}" -v interval="${CONFIG_CONV_INTERVAL_SEC}" '
            BEGIN {
                for (d = dt; d >= 1; d--) {
                    if (interval % d == 0) {
                        print d
                        exit
                    }
                }
            }
        ')
    fi
    echo -e "  Mesh resolution (nominalMinDc)  : ${MESH_RES_KM} km"
    echo -e "  Config DT calculated (6x mesh)  : ${CONFIG_DT_CALC} s"                                                                                                                                                  
    echo -e "  Config DT adjusted (considering CONV_INTERVAL - ${CONFIG_CONV_INTERVAL_SEC} s) : ${CONFIG_DT} s\n"
fi
#----------------------------------------------------------------------------------------------------


# Setting configuration to apply or not lateral boundary conditions and output filename: ------------
#----------------------------------------------------------------------------------------------------
[[ $MODERUN == "R" ]] && APPLY_LBCS=true
[[ $MODERUN == "G" ]] && APPLY_LBCS=false
#----------------------------------------------------------------------------------------------------


# Calculating final forecast dates in model namelist format: DD_HH:MM:SS 
#----------------------------------------------------------------------------------------------------
# using: start_date(yyyymmdd) + FCST(hh) :
ind=$(awk -v f=$FCST 'BEGIN { printf "%02d", int(f/24) }')
inh=$(awk -v f=$FCST 'BEGIN { printf "%02.0f", (f/24 - int(f/24))*24 }')
DD_HHMMSS_forecast=$(echo "${ind}_${inh}:00:00")
#----------------------------------------------------------------------------------------------------


# Download mesh files and generate graph partitions: ------------------------------------------------
#----------------------------------------------------------------------------------------------------
if [ ! -s ${DATAIN}/fixed/x1.${RES}.graph.info.part.${cores} ]
then
   if [ ! -s ${DATAIN}/fixed/x1.${RES}.graph.info ]
   then
      if [[ $MODERUN == "G" ]]
      then
         echo -e "${GREEN}==>${NC} downloading meshes tgz files ... \n"
         cd ${DATAIN}/fixed
         if wget --no-check-certificate https://www2.mmm.ucar.edu/projects/mpas/atmosphere_meshes/x1.${RES}.tar.gz
         then
            tar -xzvf x1.${RES}.tar.gz
            rm -fr x1.${RES}.tar.gz
         else
            echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
            echo -e  "${RED}==>${NC} Run Model phase fails: Global file 'x1.${RES}.tar.gz' not found on 'MPAS atmosphere meshes site'.\n"
            echo -e  "${RED}==>${NC} Exiting script.\n"
            exit 1
         fi
      else
         echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
         echo -e  "${RED}==>${NC} Run Model phase fails: Regional file 'x1.${RES}.graph.info' not found in '${DATAIN}/fixed'.\n"
         echo -e  "${RED}==>${NC} Exiting script.\n"
         exit 1
      fi
   fi
   echo -e "${GREEN}==>${NC} Creating x1.${RES}.graph.info.part.${cores} ... \n"
   cd ${DATAIN}/fixed
   source ${STOOLS}/cmd-gpmetis
   chmod 755 *
fi
#----------------------------------------------------------------------------------------------------


# Verify required files: ----------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
#check config_native_gwd_gsl_static is true you need ugwp_oro_data.nc file
if grep -qE "^\s*config_native_gwd_gsl_static\s*=\s*true\s*(!.*)?$" ${SCRIPTS}/namelists/namelist.init_atmosphere.STATIC; then
    files_needed=("${SCRIPTS}/namelists/stream_list.atmosphere.output" "${SCRIPTS}/namelists/stream_list.atmosphere.diagnostics${VARTABLE}" "${SCRIPTS}/namelists/stream_list.atmosphere.surface" "${EXECS}/atmosphere_model" "${DATAIN}/fixed/x1.${RES}.static.nc" "${DATAIN}/fixed/x1.${RES}.ugwp_oro_data.nc" "${DATAIN}/fixed/x1.${RES}.graph.info.part.${cores}" "${DATAOUT}/${YYYYMMDDHHi}/Pre/x1.${RES}.init.nc" "${DATAIN}/fixed/Vtable.${EXP}" "${DATAIN}/fixed/ugwp_limb_tau.nc")
else
    files_needed=("${SCRIPTS}/namelists/stream_list.atmosphere.output" "${SCRIPTS}/namelists/stream_list.atmosphere.diagnostics${VARTABLE}" "${SCRIPTS}/namelists/stream_list.atmosphere.surface" "${EXECS}/atmosphere_model" "${DATAIN}/fixed/x1.${RES}.static.nc" "${DATAIN}/fixed/x1.${RES}.graph.info.part.${cores}" "${DATAOUT}/${YYYYMMDDHHi}/Pre/x1.${RES}.init.nc" "${DATAIN}/fixed/Vtable.${EXP}" "${DATAIN}/fixed/ugwp_limb_tau.nc")
fi

for file in "${files_needed[@]}"
do
  if [ ! -s "${file}" ]
  then
    echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"   
    echo -e  "${RED}==>${NC} [${0}] At least the file ${file} was not generated. \n"
    exit 1
  fi
done
#----------------------------------------------------------------------------------------------------


# Model phase: --------------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
cp -f ${EXECS}/atmosphere_model ${DIRRUN}
cp -f ${DATAIN}/fixed/*TBL ${DIRRUN}
cp -f ${DATAIN}/fixed/*DBL ${DIRRUN}
cp -f ${DATAIN}/fixed/*DATA ${DIRRUN}
cp -f ${DATAIN}/fixed/x1.${RES}.static.nc ${DIRRUN}
cp -f ${DATAIN}/fixed/x1.${RES}.graph.info.part.${cores} ${DIRRUN}
cp -f ${DATAOUT}/${YYYYMMDDHHi}/Pre/x1.${RES}.init.nc ${DIRRUN}
cp -f ${DATAIN}/fixed/Vtable.${EXP} ${DIRRUN}
cp -f ${DATAIN}/fixed/ugwp_limb_tau.nc ${DIRRUN}
#check config_native_gwd_gsl_static is true you need ugwp_oro_data.nc file
if grep -qE "^\s*config_native_gwd_gsl_static\s*=\s*true\s*(!.*)?$" ${SCRIPTS}/namelists/namelist.init_atmosphere.STATIC; then
    cp -f ${DATAIN}/fixed/x1.${RES}.ugwp_oro_data.nc ${DIRRUN}
    cp -f ${SCRIPTS}/namelists/stream_list.atmosphere.diag_ugwp${VARTABLE} ${DIRRUN}/stream_list.atmosphere.diag_ugwp
else
    : #config_native_gwd_gsl_static is false
fi

if [[ $MODERUN == "R" ]]; then
   cp -f ${DATAOUT}/${YYYYMMDDHHi}/Pre/lbc*.nc ${DIRRUN}
fi
if [[ ${EXP} == "GFS" ||  ${EXP} == "ERA" ]]
then
   sed -e "s,#LABELI#,${start_date},g;s,#FCSTS#,${DD_HHMMSS_forecast},g;s,#RES#,${RES},g;
s,#CONFIG_DT#,${CONFIG_DT},g;s,#CONFIG_LEN_DISP#,${CONFIG_LEN_DISP},g;s,#CONFIG_CONV_INTERVAL#,${CONFIG_CONV_INTERVAL},g;s,#APPLY_LBCS#,${APPLY_LBCS},g" \
   ${SCRIPTS}/namelists/namelist.atmosphere.TEMPLATE > ${DIRRUN}/namelist.atmosphere
   
   sed -e "s,#RES#,${RES},g;s,#RORG#,${MODERUN},g;s,#LBCINT#,${LBCINT},g;s,#CIORIG#,${EXP},g;s,#LABELI#,${YYYYMMDDHHi},g;s,#NLEV#,${NLEV},g" \
   ${SCRIPTS}/namelists/streams.atmosphere.TEMPLATE > ${DIRRUN}/streams.atmosphere
fi
cp -f ${SCRIPTS}/namelists/stream_list.atmosphere.output ${DIRRUN}
cp -f ${SCRIPTS}/namelists/stream_list.atmosphere.diagnostics${VARTABLE} ${DIRRUN}/stream_list.atmosphere.diagnostics
cp -f ${SCRIPTS}/namelists/stream_list.atmosphere.surface ${DIRRUN}
#cp -f ${SCRIPTS}/setenv.bash ${DIRRUN}

if [ "$USE_SST_BCS" = true ]; then
    files_needed=("${DATAOUT}/${YYYYMMDDHHi}/Pre/x1.${RES}.sfc_update.nc")
    for file in "${files_needed[@]}"
    do
        if [ ! -s "${file}" ]
        then
            echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"
            echo -e  "${RED}==>${NC} [${0}] At least the file ${file} was not generated. \n"
            exit -1
        fi
    done
    cp -f ${DATAOUT}/${YYYYMMDDHHi}/Pre/x1.${RES}.sfc_update.nc ${DIRRUN}
    sed -i "s,config_sst_update = .*,config_sst_update = true," ${DIRRUN}/namelist.atmosphere
    sed -i '/name="surface"/,/\/>/ s/input_interval="none"/input_interval="86400"/' ${DIRRUN}/streams.atmosphere
fi

chmod 755 ${DIRRUN}
rm -f ${DIRRUN}/model.bash 

source ${STOOLS}/3makemodel
chmod a+x ${DIRRUN}/model.bash

source ${STOOLS}/3runmodel
mv ${DIRRUN}/model.bash ${DATAOUT}/${YYYYMMDDHHi}/Model/logs
#----------------------------------------------------------------------------------------------------


# Verify Model output files: ------------------------------------------------------------------------
#----------------------------------------------------------------------------------------------------
output_interval=${t_strouthor}
nfiles=$(echo "$FCST/$output_interval + 1" | ${BC})
for ii in $(seq 1 ${nfiles})
do
   i=$(printf "%04d" ${ii})
   hh=${YYYYMMDDHHi:8:2}
   currentdate=$(date -d "${YYYYMMDDHHi:0:8} ${hh}:00:00 $(echo "(${i}-1)*${t_strout:0:2}" | ${BC}) hours $(echo "(${i}-1)*${t_strout:3:2}" | ${BC}) minutes $(echo "(${i}-1)*${t_strout:6:2}" | ${BC}) seconds" +"%Y%m%d%H.%M.%S")
   file=MONAN_DIAG_${MODERUN}_MOD_${EXP}_${YYYYMMDDHHi}_${currentdate}.x${RES}L55.nc

   if [ ! -s ${DATAOUT}/${YYYYMMDDHHi}/Model/${file} ]
   then
    echo -e  "\n${RED}==>${NC} ***** ATTENTION *****\n"   
    echo -e  "${RED}==>${NC} [${0}] At least the file ${DATAOUT}/${YYYYMMDDHHi}/Model/${file} was not generated. \n"
    exit 1
   fi

done
#----------------------------------------------------------------------------------------------------


chmod -R 755 ${DATAOUT}/${YYYYMMDDHHi}/Model/*
rm -fr ${DIRRUN}

echo -e "\n$(basename "$0") completed successfully.\n"

